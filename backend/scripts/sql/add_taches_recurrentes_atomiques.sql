-- À exécuter avant le déploiement du backend. Idempotent.
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS date_fin timestamptz;
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS toute_journee boolean NOT NULL DEFAULT false;
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS recurrence_config jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS assigne_a text NOT NULL DEFAULT '';
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS checklist jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS progression text NOT NULL DEFAULT 'a_faire';
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS alerte_precedente_id uuid;

CREATE UNIQUE INDEX IF NOT EXISTS alertes_occurrence_precedente_unique
  ON public.alertes (company_id, alerte_precedente_id)
  WHERE alerte_precedente_id IS NOT NULL;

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
    SELECT id INTO suivante FROM public.alertes
      WHERE company_id = p_company_id AND alerte_precedente_id = p_alerte_id;
    RETURN jsonb_build_object('alerte', to_jsonb(t), 'prochaineId', suivante, 'alreadyDone', true);
  END IF;
  IF t.statut <> 'active' OR t.updated_at IS DISTINCT FROM p_updated_at THEN
    RAISE EXCEPTION 'La tâche a changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  IF COALESCE(t.recurrence, 'aucune') <> 'aucune' AND p_prochaine IS NULL THEN
    RAISE EXCEPTION 'Impossible de calculer la prochaine occurrence.';
  END IF;
  IF COALESCE(t.recurrence, 'aucune') = 'aucune' AND p_prochaine IS NOT NULL THEN
    RAISE EXCEPTION 'Occurrence inattendue pour une tâche non récurrente.';
  END IF;
  UPDATE public.alertes SET statut = 'faite', updated_at = now()
    WHERE company_id = p_company_id AND id = p_alerte_id RETURNING * INTO t;
  IF p_prochaine IS NOT NULL THEN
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
  UPDATE public.alertes SET statut = 'active', updated_at = now()
    WHERE company_id = p_company_id AND id = p_alerte_id RETURNING * INTO t;
  RETURN to_jsonb(t);
END;
$$;

REVOKE ALL ON FUNCTION public.terminer_alerte_atomique(uuid, uuid, timestamptz, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rouvrir_alerte_atomique(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terminer_alerte_atomique(uuid, uuid, timestamptz, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.rouvrir_alerte_atomique(uuid, uuid, uuid) TO service_role;
