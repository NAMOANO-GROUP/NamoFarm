-- À exécuter dans Supabase avant de déployer le backend.
ALTER TABLE public.alertes ADD COLUMN IF NOT EXISTS crm_tache_id uuid REFERENCES public.crm_taches(id) ON DELETE SET NULL;
CREATE UNIQUE INDEX IF NOT EXISTS alertes_crm_tache_unique
  ON public.alertes(company_id, crm_tache_id) WHERE source = 'crm_tache' AND crm_tache_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.retirer_archive_tache_crm_rouverte()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF OLD.statut = 'terminee' AND NEW.statut IS DISTINCT FROM 'terminee' THEN
    DELETE FROM public.alertes
      WHERE company_id = NEW.company_id AND crm_tache_id = NEW.id AND source = 'crm_tache';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS retirer_archive_tache_crm_rouverte ON public.crm_taches;
CREATE TRIGGER retirer_archive_tache_crm_rouverte AFTER UPDATE OF statut ON public.crm_taches
  FOR EACH ROW EXECUTE FUNCTION public.retirer_archive_tache_crm_rouverte();

CREATE OR REPLACE FUNCTION public.terminer_tache_crm_atomique(p_company_id uuid, p_tache_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  t public.crm_taches%ROWTYPE;
  archive public.alertes%ROWTYPE;
  deja_terminee boolean;
BEGIN
  SELECT * INTO t FROM public.crm_taches
    WHERE company_id = p_company_id AND id = p_tache_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tâche CRM introuvable' USING ERRCODE = 'P0002';
  END IF;
  deja_terminee := t.statut = 'terminee';
  SELECT * INTO archive FROM public.alertes
    WHERE company_id = p_company_id AND crm_tache_id = p_tache_id AND source = 'crm_tache';
  IF FOUND AND NOT deja_terminee THEN
    RAISE EXCEPTION 'Une archive existe déjà pour cette tâche. Vérifiez son état.' USING ERRCODE = '40001';
  END IF;
  IF NOT deja_terminee THEN
    UPDATE public.crm_taches SET statut = 'terminee', updated_at = now()
      WHERE company_id = p_company_id AND id = p_tache_id RETURNING * INTO t;
  END IF;
  IF archive.id IS NULL THEN
    INSERT INTO public.alertes
      (company_id, crm_tache_id, titre, message, type, date_echeance, statut,
       recurrence, priorite, source, automatique, updated_at)
    VALUES
      (p_company_id, t.id, COALESCE(NULLIF(t.titre, ''), 'Relance CRM'),
       COALESCE(NULLIF(t.description, ''), 'Tâche CRM terminée'), 'vente',
       COALESCE(t.date_echeance, now()), 'faite', 'aucune',
       COALESCE(NULLIF(t.priorite, ''), 'moyenne'), 'crm_tache', true, now())
    RETURNING * INTO archive;
  END IF;
  RETURN jsonb_build_object('tache', to_jsonb(t), 'alreadyDone', deja_terminee);
END;
$$;

CREATE OR REPLACE FUNCTION public.rouvrir_tache_crm_atomique(p_company_id uuid, p_alerte_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  tache_id uuid;
  t public.crm_taches%ROWTYPE;
  archive public.alertes%ROWTYPE;
BEGIN
  SELECT crm_tache_id INTO tache_id FROM public.alertes
    WHERE company_id = p_company_id AND id = p_alerte_id AND source = 'crm_tache' AND automatique;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Archive CRM introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF tache_id IS NULL THEN
    RAISE EXCEPTION 'Cette ancienne archive ne permet pas d’identifier la tâche. Vérifiez-la manuellement.' USING ERRCODE = '40001';
  END IF;
  SELECT * INTO t FROM public.crm_taches
    WHERE company_id = p_company_id AND id = tache_id FOR UPDATE;
  IF NOT FOUND OR t.statut <> 'terminee' THEN
    RAISE EXCEPTION 'La tâche CRM a changé ou est introuvable. Actualisez puis vérifiez.' USING ERRCODE = '40001';
  END IF;
  SELECT * INTO archive FROM public.alertes
    WHERE company_id = p_company_id AND id = p_alerte_id AND crm_tache_id = tache_id
      AND source = 'crm_tache' AND automatique FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'L’archive CRM a changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  UPDATE public.crm_taches SET statut = 'a_faire', updated_at = now()
    WHERE company_id = p_company_id AND id = tache_id;
  DELETE FROM public.alertes WHERE company_id = p_company_id AND id = p_alerte_id;
  RETURN to_jsonb(archive);
END;
$$;

REVOKE ALL ON FUNCTION public.terminer_tache_crm_atomique(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rouvrir_tache_crm_atomique(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.retirer_archive_tache_crm_rouverte() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terminer_tache_crm_atomique(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.rouvrir_tache_crm_atomique(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.retirer_archive_tache_crm_rouverte() TO service_role;
