-- À exécuter dans Supabase avant le déploiement du backend.
CREATE OR REPLACE FUNCTION public.ajouter_evenement_sante_atomique(
  p_company_id uuid, p_bande_id uuid, p_evenements_avant jsonb, p_evenements_apres jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  bande_modifiee public.bandes%ROWTYPE;
BEGIN
  IF p_evenements_apres IS NULL OR jsonb_typeof(p_evenements_apres) <> 'array' THEN
    RAISE EXCEPTION 'Événements sanitaires invalides';
  END IF;
  UPDATE public.bandes SET evenements_sante = p_evenements_apres, updated_at = now()
  WHERE company_id = p_company_id AND id = p_bande_id
    AND evenements_sante IS NOT DISTINCT FROM p_evenements_avant
  RETURNING * INTO bande_modifiee;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Les événements sanitaires ont changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  RETURN to_jsonb(bande_modifiee);
END;
$$;

CREATE OR REPLACE FUNCTION public.enregistrer_interaction_crm_atomique(
  p_company_id uuid, p_client_id uuid, p_interaction jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  entree public.crm_interactions%ROWTYPE;
  resultat public.crm_interactions%ROWTYPE;
BEGIN
  entree := jsonb_populate_record(NULL::public.crm_interactions, p_interaction);
  UPDATE public.clients SET dernier_contact_le = entree.date_interaction, updated_at = now()
    WHERE company_id = p_company_id AND id = p_client_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Client introuvable' USING ERRCODE = 'P0002';
  END IF;
  INSERT INTO public.crm_interactions
    (company_id, client_id, commande_id, type, sujet, contenu, auteur, date_interaction, pieces_jointes, updated_at)
  VALUES
    (p_company_id, p_client_id, entree.commande_id, entree.type, entree.sujet, entree.contenu,
     entree.auteur, entree.date_interaction, entree.pieces_jointes, now())
  RETURNING * INTO resultat;
  RETURN to_jsonb(resultat);
END;
$$;

REVOKE ALL ON FUNCTION public.ajouter_evenement_sante_atomique(uuid, uuid, jsonb, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enregistrer_interaction_crm_atomique(uuid, uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ajouter_evenement_sante_atomique(uuid, uuid, jsonb, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.enregistrer_interaction_crm_atomique(uuid, uuid, jsonb) TO service_role;
