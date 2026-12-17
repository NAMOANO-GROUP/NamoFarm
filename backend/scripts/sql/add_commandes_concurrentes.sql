-- À exécuter dans Supabase avant de déployer le backend.
CREATE OR REPLACE FUNCTION public.modifier_commande_non_payee_atomique(
  p_company_id uuid, p_commande_id uuid, p_commande_avant jsonb,
  p_modifications jsonb, p_supprimer boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  avant jsonb;
  resultat jsonb;
  affectations text;
BEGIN
  SELECT to_jsonb(c) INTO avant FROM public.commandes c
    WHERE c.company_id = p_company_id AND c.id = p_commande_id FOR UPDATE;
  IF avant IS DISTINCT FROM p_commande_avant OR avant IS NULL OR avant->>'statut' = 'payee' THEN
    RAISE EXCEPTION 'La commande a changé ou est introuvable. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;

  IF p_supprimer THEN
    DELETE FROM public.commandes c WHERE c.company_id = p_company_id AND c.id = p_commande_id;
    RETURN avant;
  END IF;

  IF p_modifications IS NULL OR jsonb_typeof(p_modifications) <> 'object'
     OR p_modifications = '{}'::jsonb
     OR EXISTS (
       SELECT 1 FROM jsonb_object_keys(p_modifications) AS cle
       WHERE cle NOT IN ('client_id', 'bande_id', 'produits', 'montant_total',
         'statut', 'date_livraison', 'notes', 'livraisons', 'historique_actions',
         'commentaires', 'updated_at')
     )
     OR p_modifications->>'statut' = 'payee' THEN
    RAISE EXCEPTION 'Modifications de commande invalides';
  END IF;

  SELECT string_agg(format('%1$I = (jsonb_populate_record(c, $1)).%1$I', cle), ', ')
    INTO affectations FROM jsonb_object_keys(p_modifications) AS cle;
  EXECUTE format(
    'UPDATE public.commandes AS c SET %s WHERE c.company_id = $2 AND c.id = $3 RETURNING to_jsonb(c)',
    affectations
  ) INTO resultat USING p_modifications, p_company_id, p_commande_id;
  RETURN resultat;
END;
$$;

REVOKE ALL ON FUNCTION public.modifier_commande_non_payee_atomique(uuid, uuid, jsonb, jsonb, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.modifier_commande_non_payee_atomique(uuid, uuid, jsonb, jsonb, boolean) TO service_role;
