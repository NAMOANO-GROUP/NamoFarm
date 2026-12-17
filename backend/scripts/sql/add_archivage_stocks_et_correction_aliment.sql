-- À exécuter dans Supabase avant le déploiement du backend.
ALTER TABLE public.stocks ADD COLUMN IF NOT EXISTS est_archive boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.corriger_alimentation_bande_atomique(
  p_company_id uuid, p_bande_id uuid, p_suivi_avant jsonb, p_suivi_apres jsonb,
  p_ancien_id uuid, p_ancien_quantite_avant numeric, p_ancien_mouvements_avant jsonb,
  p_ancien_quantite_apres numeric, p_ancien_mouvements_apres jsonb,
  p_nouveau_id uuid, p_nouveau_quantite_avant numeric, p_nouveau_mouvements_avant jsonb,
  p_nouveau_prix_avant numeric, p_nouveau_quantite_apres numeric, p_nouveau_mouvements_apres jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  bande_modifiee public.bandes%ROWTYPE;
BEGIN
  IF p_ancien_id IS NULL OR p_nouveau_id IS NULL OR p_suivi_apres IS NULL
     OR jsonb_typeof(p_suivi_apres) <> 'array' THEN
    RAISE EXCEPTION 'Données de suivi invalides';
  END IF;

  -- Même ordre que la correction de suivi existante : stocks avant bande.
  PERFORM id FROM public.stocks
    WHERE company_id = p_company_id AND id IN (p_ancien_id, p_nouveau_id)
    ORDER BY id FOR UPDATE;

  IF NOT EXISTS (
    SELECT 1 FROM public.stocks WHERE company_id = p_company_id AND id = p_nouveau_id
      AND NOT est_archive AND categorie = 'aliment'
      AND quantite_actuelle IS NOT DISTINCT FROM p_nouveau_quantite_avant
      AND mouvements IS NOT DISTINCT FROM p_nouveau_mouvements_avant
      AND prix_unitaire IS NOT DISTINCT FROM p_nouveau_prix_avant
  ) THEN
    RAISE EXCEPTION 'Le stock cible a changé, est archivé ou introuvable. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;

  IF p_ancien_id <> p_nouveau_id THEN
    IF p_ancien_quantite_apres IS NULL OR p_ancien_quantite_apres < 0
       OR p_nouveau_quantite_apres IS NULL OR p_nouveau_quantite_apres < 0
       OR p_ancien_mouvements_apres IS NULL OR jsonb_typeof(p_ancien_mouvements_apres) <> 'array'
       OR p_nouveau_mouvements_apres IS NULL OR jsonb_typeof(p_nouveau_mouvements_apres) <> 'array' THEN
      RAISE EXCEPTION 'Données de stock invalides';
    END IF;
    UPDATE public.stocks SET quantite_actuelle = p_ancien_quantite_apres,
      mouvements = p_ancien_mouvements_apres, updated_at = now()
    WHERE company_id = p_company_id AND id = p_ancien_id
      AND quantite_actuelle IS NOT DISTINCT FROM p_ancien_quantite_avant
      AND mouvements IS NOT DISTINCT FROM p_ancien_mouvements_avant;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Le stock d’origine a changé ou est introuvable. Actualisez puis réessayez.' USING ERRCODE = '40001';
    END IF;
    UPDATE public.stocks SET quantite_actuelle = p_nouveau_quantite_apres,
      mouvements = p_nouveau_mouvements_apres, updated_at = now()
    WHERE company_id = p_company_id AND id = p_nouveau_id;
  END IF;

  UPDATE public.bandes SET suivi_journalier = p_suivi_apres, updated_at = now()
  WHERE company_id = p_company_id AND id = p_bande_id
    AND suivi_journalier IS NOT DISTINCT FROM p_suivi_avant
  RETURNING * INTO bande_modifiee;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Le suivi a changé ou est introuvable. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  RETURN to_jsonb(bande_modifiee);
END;
$$;

REVOKE ALL ON FUNCTION public.corriger_alimentation_bande_atomique(uuid, uuid, jsonb, jsonb, uuid, numeric, jsonb, numeric, jsonb, uuid, numeric, jsonb, numeric, numeric, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.corriger_alimentation_bande_atomique(uuid, uuid, jsonb, jsonb, uuid, numeric, jsonb, numeric, jsonb, uuid, numeric, jsonb, numeric, numeric, jsonb) TO service_role;

CREATE OR REPLACE FUNCTION public.rattraper_effectif_commande_atomique(
  p_company_id uuid, p_commande_id uuid, p_commande_avant jsonb,
  p_bande_id uuid, p_quantite integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  avant jsonb;
  bande public.bandes%ROWTYPE;
  historique jsonb;
BEGIN
  IF p_quantite IS NULL OR p_quantite <= 0 OR p_bande_id IS NULL THEN
    RAISE EXCEPTION 'Données de rattrapage invalides';
  END IF;
  SELECT to_jsonb(c) INTO avant FROM public.commandes c
    WHERE c.company_id = p_company_id AND c.id = p_commande_id FOR UPDATE;
  IF avant IS NULL THEN
    RAISE EXCEPTION 'Commande introuvable' USING ERRCODE = '40001';
  END IF;
  historique := COALESCE(NULLIF(avant->'historique_actions', 'null'::jsonb), '[]'::jsonb);
  IF jsonb_typeof(historique) <> 'array' THEN
    RAISE EXCEPTION 'Historique de commande invalide';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(historique) h WHERE h->>'action' = 'effectif_bande_deduit') THEN
    RETURN jsonb_build_object('statut', 'deja_traitee');
  END IF;
  IF avant IS DISTINCT FROM p_commande_avant OR avant->>'statut' <> 'payee'
     OR avant->>'bande_id' IS DISTINCT FROM p_bande_id::text THEN
    RAISE EXCEPTION 'La commande a changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;

  SELECT * INTO bande FROM public.bandes b
    WHERE b.company_id = p_company_id AND b.id = p_bande_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bande introuvable pour la commande %', p_commande_id;
  END IF;
  IF bande.nombre_actuel < p_quantite THEN
    RETURN jsonb_build_object('statut', 'insuffisant', 'bande', bande.nom);
  END IF;
  UPDATE public.bandes SET nombre_actuel = nombre_actuel - p_quantite, updated_at = now()
    WHERE company_id = p_company_id AND id = p_bande_id;
  historique := historique || jsonb_build_array(jsonb_build_object(
    'action', 'effectif_bande_deduit', 'auteur', 'Rattrapage des ventes',
    'details', p_quantite || ' sujet(s) retiré(s) de l''effectif de la bande ' || COALESCE(bande.nom, ''),
    'quantite', p_quantite, 'date', now()
  ));
  UPDATE public.commandes SET historique_actions = historique, updated_at = now()
    WHERE company_id = p_company_id AND id = p_commande_id;
  RETURN jsonb_build_object('statut', 'traitee');
END;
$$;

REVOKE ALL ON FUNCTION public.rattraper_effectif_commande_atomique(uuid, uuid, jsonb, uuid, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rattraper_effectif_commande_atomique(uuid, uuid, jsonb, uuid, integer) TO service_role;
