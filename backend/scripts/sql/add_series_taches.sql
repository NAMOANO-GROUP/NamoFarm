-- Séries de tâches récurrentes (toutes les occurrences créées à l'avance).
-- Prérequis : add_taches_recurrentes_atomiques.sql. Idempotent.
-- Les occurrences d'une série ont alerte_precedente_id NULL : l'index unique
-- alertes_occurrence_precedente_unique (partiel) ne les concerne pas.
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS serie_id uuid;
CREATE INDEX IF NOT EXISTS alertes_serie_idx ON public.alertes (company_id, serie_id);

CREATE OR REPLACE FUNCTION public.terminer_alerte_atomique(
  p_company_id uuid, p_alerte_id uuid, p_updated_at timestamptz, p_prochaine jsonb
)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp AS $$
DECLARE
  t public.alertes%ROWTYPE;
  suivante uuid;
BEGIN
  SELECT * INTO t FROM public.alertes
    WHERE company_id = p_company_id AND id = p_alerte_id AND NOT automatique FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tâche introuvable.' USING ERRCODE = '40001';
  END IF;
  IF t.statut = 'faite' THEN
    IF t.serie_id IS NULL THEN
      SELECT id INTO suivante FROM public.alertes
        WHERE company_id = p_company_id AND alerte_precedente_id = p_alerte_id;
    END IF;
    RETURN jsonb_build_object('alerte', to_jsonb(t), 'prochaineId', suivante, 'alreadyDone', true);
  END IF;
  IF t.statut <> 'active' OR t.updated_at IS DISTINCT FROM p_updated_at THEN
    RAISE EXCEPTION 'La tâche a changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  IF t.serie_id IS NULL THEN
    IF COALESCE(t.recurrence, 'aucune') <> 'aucune' AND p_prochaine IS NULL THEN
      RAISE EXCEPTION 'Impossible de calculer la prochaine occurrence.';
    END IF;
    IF COALESCE(t.recurrence, 'aucune') = 'aucune' AND p_prochaine IS NOT NULL THEN
      RAISE EXCEPTION 'Occurrence inattendue pour une tâche non récurrente.';
    END IF;
  END IF;
  UPDATE public.alertes SET statut = 'faite', updated_at = now()
    WHERE company_id = p_company_id AND id = p_alerte_id RETURNING * INTO t;
  IF t.serie_id IS NULL AND p_prochaine IS NOT NULL THEN
    INSERT INTO public.alertes (
      company_id, titre, message, type, date_echeance, date_fin, toute_journee, bande_id,
      statut, recurrence, recurrence_config, priorite, source, automatique, assigne_a,
      checklist, progression, alerte_precedente_id, created_at, updated_at
    ) VALUES (
      p_company_id, t.titre, t.message, t.type, (p_prochaine->>'date_echeance')::timestamptz,
      (p_prochaine->>'date_fin')::timestamptz, t.toute_journee, t.bande_id,
      'active', t.recurrence, t.recurrence_config, t.priorite, t.source, false, t.assigne_a,
      p_prochaine->'checklist', 'a_faire', t.id, now(), now()
    ) RETURNING id INTO suivante;
  END IF;
  RETURN jsonb_build_object('alerte', to_jsonb(t), 'prochaineId', suivante, 'alreadyDone', false);
END;
$$;

CREATE OR REPLACE FUNCTION public.rouvrir_alerte_atomique(
  p_company_id uuid, p_alerte_id uuid, p_prochaine_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp AS $$
DECLARE
  t public.alertes%ROWTYPE;
  suivante public.alertes%ROWTYPE;
BEGIN
  SELECT * INTO t FROM public.alertes
    WHERE company_id = p_company_id AND id = p_alerte_id AND NOT automatique FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tâche introuvable.' USING ERRCODE = '40001';
  END IF;
  IF t.statut = 'active' THEN RETURN to_jsonb(t); END IF;
  IF t.statut <> 'faite' THEN
    RAISE EXCEPTION 'La tâche a changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  IF t.serie_id IS NULL THEN
    SELECT * INTO suivante FROM public.alertes
      WHERE company_id = p_company_id AND alerte_precedente_id = p_alerte_id FOR UPDATE;
    IF p_prochaine_id IS NOT NULL AND (suivante.id IS NULL OR suivante.id <> p_prochaine_id) THEN
      RAISE EXCEPTION 'La prochaine occurrence a changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
    END IF;
    IF suivante.id IS NULL AND COALESCE(t.recurrence, 'aucune') <> 'aucune' THEN
      RAISE EXCEPTION 'Occurrence suivante introuvable : vérifiez la série avant de rouvrir cette tâche.' USING ERRCODE = '40001';
    END IF;
    IF suivante.id IS NOT NULL THEN
      IF suivante.statut <> 'active' OR suivante.updated_at IS DISTINCT FROM suivante.created_at THEN
        RAISE EXCEPTION 'La prochaine occurrence a déjà été modifiée. Conservez-la ou traitez-la manuellement.' USING ERRCODE = '40001';
      END IF;
      DELETE FROM public.alertes WHERE company_id = p_company_id AND id = suivante.id;
    END IF;
  END IF;
  UPDATE public.alertes SET statut = 'active', updated_at = now()
    WHERE company_id = p_company_id AND id = p_alerte_id RETURNING * INTO t;
  RETURN to_jsonb(t);
END;
$$;

REVOKE ALL ON FUNCTION public.terminer_alerte_atomique(uuid, uuid, timestamptz, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rouvrir_alerte_atomique(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terminer_alerte_atomique(uuid, uuid, timestamptz, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.rouvrir_alerte_atomique(uuid, uuid, uuid) TO service_role;

-- Conversion des tâches récurrentes actives existantes (mêmes règles que services/task_utils.js).
-- Seules les occurrences à venir sont ajoutées ; les calculs sont faits en UTC.
DO $$
DECLARE
  t public.alertes%ROWTYPE;
  cfg jsonb;
  serie uuid;
  debut timestamp;
  d timestamp;
  mois_cible timestamp;
  horizon timestamp;
  aujourdhui timestamp := date_trunc('day', now() AT TIME ZONE 'UTC');
  duree interval;
  jours int[];
  jour_mois int;
  mois int;
  nombre int;
  fin date;
  etapes jsonb;
  k int;
  total int;
BEGIN
  FOR t IN
    SELECT * FROM public.alertes
      WHERE serie_id IS NULL AND statut = 'active' AND NOT COALESCE(automatique, false)
        AND recurrence IN ('quotidien', 'hebdomadaire', 'bihebdomadaire', 'mensuel', 'annuel')
        AND date_echeance IS NOT NULL
      FOR UPDATE
  LOOP
    serie := gen_random_uuid();
    cfg := CASE WHEN jsonb_typeof(t.recurrence_config) = 'object' THEN t.recurrence_config ELSE '{}'::jsonb END;
    debut := t.date_echeance AT TIME ZONE 'UTC';
    duree := CASE WHEN t.date_fin >= t.date_echeance THEN t.date_fin - t.date_echeance END;

    jour_mois := CASE WHEN cfg->>'jourMois' ~ '^([1-9]|[12][0-9]|3[01])$'
      THEN (cfg->>'jourMois')::int ELSE extract(day FROM debut)::int END;
    mois := CASE WHEN cfg->>'mois' ~ '^([1-9]|1[0-2])$'
      THEN (cfg->>'mois')::int ELSE extract(month FROM debut)::int END;
    IF t.recurrence IN ('mensuel', 'annuel') THEN
      cfg := cfg || jsonb_build_object('jourMois', jour_mois);
    END IF;
    IF t.recurrence = 'annuel' THEN
      cfg := cfg || jsonb_build_object('mois', mois);
    END IF;

    jours := NULL;
    IF t.recurrence = 'hebdomadaire' AND jsonb_typeof(cfg->'joursSemaine') = 'array' THEN
      SELECT array_agg(v::int) INTO jours
        FROM jsonb_array_elements_text(cfg->'joursSemaine') AS v WHERE v ~ '^[1-7]$';
    END IF;

    nombre := CASE WHEN cfg->>'nombre' ~ '^[1-9][0-9]{0,5}$' THEN (cfg->>'nombre')::int END;
    fin := CASE WHEN cfg->>'fin' ~ '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$' THEN (cfg->>'fin')::date END;
    horizon := CASE WHEN fin IS NULL AND nombre IS NULL THEN
      greatest(debut, aujourdhui) + CASE WHEN t.recurrence = 'annuel' THEN interval '5 years' ELSE interval '1 year' END
    END;

    SELECT COALESCE(jsonb_agg(e || '{"fait": false}'::jsonb), '[]'::jsonb) INTO etapes
      FROM jsonb_array_elements(CASE WHEN jsonb_typeof(t.checklist) = 'array' THEN t.checklist ELSE '[]'::jsonb END) AS e
      WHERE jsonb_typeof(e) = 'object';

    UPDATE public.alertes SET serie_id = serie, recurrence_config = cfg
      WHERE company_id = t.company_id AND id = t.id;

    -- L'historique chaîné de la tâche rejoint la série (réouverture possible, jours non recréés).
    WITH RECURSIVE chaine(id) AS (
      SELECT t.alerte_precedente_id
      UNION
      SELECT a.alerte_precedente_id FROM public.alertes a JOIN chaine c ON a.id = c.id
        WHERE a.company_id = t.company_id
    )
    UPDATE public.alertes SET serie_id = serie
      WHERE company_id = t.company_id AND serie_id IS NULL AND statut <> 'active'
        AND id IN (SELECT id FROM chaine WHERE id IS NOT NULL);

    d := debut;
    k := 0;
    total := 1;       -- occurrences de la série selon la règle
    FOR i IN 1..20000 LOOP
      EXIT WHEN total >= COALESCE(nombre, 1000000);
      IF t.recurrence IN ('mensuel', 'annuel') THEN
        k := k + 1;
        IF t.recurrence = 'mensuel' THEN
          mois_cible := date_trunc('month', debut) + make_interval(months => k);
        ELSE
          mois_cible := make_timestamp(extract(year FROM debut)::int + k, mois, 1, 0, 0, 0);
        END IF;
        d := mois_cible
          + make_interval(days => least(jour_mois, extract(day FROM mois_cible + interval '1 month' - interval '1 day')::int) - 1)
          + (debut - date_trunc('day', debut));
      ELSIF jours IS NOT NULL THEN
        d := d + interval '1 day';
        CONTINUE WHEN NOT extract(isodow FROM d)::int = ANY (jours);
      ELSE
        d := d + CASE t.recurrence WHEN 'quotidien' THEN interval '1 day'
          WHEN 'hebdomadaire' THEN interval '7 days' ELSE interval '14 days' END;
      END IF;
      EXIT WHEN d >= horizon OR d::date > fin;
      total := total + 1;
      CONTINUE WHEN d < aujourdhui;

      INSERT INTO public.alertes (
        company_id, titre, message, type, date_echeance, date_fin, toute_journee, bande_id,
        statut, recurrence, recurrence_config, priorite, source, automatique, assigne_a,
        checklist, progression, serie_id, created_at, updated_at
      ) VALUES (
        t.company_id, t.titre, t.message, t.type, d AT TIME ZONE 'UTC', (d AT TIME ZONE 'UTC') + duree,
        t.toute_journee, t.bande_id, 'active', t.recurrence, cfg, t.priorite, t.source, false, t.assigne_a,
        etapes, 'a_faire', serie, now(), now()
      );
      -- 400 occurrences au maximum, tâche existante comprise.
      EXIT WHEN (SELECT count(*) FROM public.alertes
        WHERE company_id = t.company_id AND serie_id = serie AND statut = 'active') >= 400;
    END LOOP;
  END LOOP;
END;
$$;

NOTIFY pgrst, 'reload schema';
