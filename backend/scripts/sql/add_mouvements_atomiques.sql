-- À exécuter dans Supabase avant de déployer le backend.
CREATE OR REPLACE FUNCTION public.inserer_tresorerie_atomique(p_company_id uuid, p_finance jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  mouvement_id uuid;
BEGIN
  INSERT INTO public.tresorerie_mouvements
    (company_id, nature, source, qui_nom, qui_prenom, categorie, type, montant,
     date_mouvement, commentaire, reference_type, reference_id, externe_cle)
  VALUES
    (p_company_id, p_finance->>'nature', p_finance->>'source',
     COALESCE(p_finance->>'qui_nom', ''), COALESCE(p_finance->>'qui_prenom', ''),
     COALESCE(p_finance->>'categorie', ''), COALESCE(p_finance->>'type', ''),
     (p_finance->>'montant')::numeric, (p_finance->>'date_mouvement')::timestamptz,
     p_finance->>'commentaire', p_finance->>'reference_type',
     p_finance->>'reference_id', p_finance->>'externe_cle')
  RETURNING id INTO mouvement_id;
  RETURN mouvement_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.enregistrer_mouvement_stock_atomique(
  p_company_id uuid, p_stock_id uuid,
  p_mouvements_avant jsonb, p_quantite_avant numeric, p_prix_avant numeric,
  p_mouvements_apres jsonb, p_quantite_apres numeric, p_prix_apres numeric,
  p_finance jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  stock_modifie jsonb;
BEGIN
  IF p_quantite_apres IS NULL OR p_quantite_apres < 0 OR p_mouvements_apres IS NULL
     OR jsonb_typeof(p_mouvements_apres) <> 'array' THEN
    RAISE EXCEPTION 'Données de stock invalides';
  END IF;
  UPDATE public.stocks AS s
  SET mouvements = p_mouvements_apres, quantite_actuelle = p_quantite_apres,
      prix_unitaire = p_prix_apres, updated_at = now()
  WHERE s.company_id = p_company_id AND s.id = p_stock_id
    AND s.mouvements IS NOT DISTINCT FROM p_mouvements_avant
    AND s.quantite_actuelle IS NOT DISTINCT FROM p_quantite_avant
    AND s.prix_unitaire IS NOT DISTINCT FROM p_prix_avant
  RETURNING to_jsonb(s) INTO stock_modifie;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Le stock a changé ou est introuvable. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  IF p_finance IS NOT NULL THEN
    PERFORM public.inserer_tresorerie_atomique(p_company_id, p_finance);
  END IF;
  RETURN stock_modifie;
END;
$$;

CREATE OR REPLACE FUNCTION public.enregistrer_mouvement_cheptel_atomique(
  p_company_id uuid, p_cheptel_id uuid,
  p_mouvements_avant jsonb, p_effectif_avant integer,
  p_mouvements_apres jsonb, p_effectif_apres integer, p_finance jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  cheptel_modifie jsonb;
BEGIN
  IF p_effectif_apres IS NULL OR p_effectif_apres < 0 OR p_mouvements_apres IS NULL
     OR jsonb_typeof(p_mouvements_apres) <> 'array' THEN
    RAISE EXCEPTION 'Données de cheptel invalides';
  END IF;
  UPDATE public.cheptels AS c
  SET mouvements = p_mouvements_apres, effectif_actuel = p_effectif_apres, updated_at = now()
  WHERE c.company_id = p_company_id AND c.id = p_cheptel_id
    AND c.mouvements IS NOT DISTINCT FROM p_mouvements_avant
    AND c.effectif_actuel IS NOT DISTINCT FROM p_effectif_avant
  RETURNING to_jsonb(c) INTO cheptel_modifie;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Le cheptel a changé ou est introuvable. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  IF p_finance IS NOT NULL THEN
    PERFORM public.inserer_tresorerie_atomique(p_company_id, p_finance);
  END IF;
  RETURN cheptel_modifie;
END;
$$;

CREATE OR REPLACE FUNCTION public.enregistrer_commande_atomique(
  p_company_id uuid, p_commande_id uuid, p_commande_avant jsonb,
  p_mode text, p_produits jsonb, p_montant numeric, p_historique jsonb,
  p_bande_id uuid, p_delta integer, p_finance jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  avant jsonb;
  commande_modifiee jsonb;
  mouvement_id uuid;
  mouvement public.tresorerie_mouvements%ROWTYPE;
  ids uuid[];
BEGIN
  IF p_mode NOT IN ('paiement', 'correction') OR p_historique IS NULL
     OR jsonb_typeof(p_historique) <> 'array' OR p_delta IS NULL
     OR (p_mode = 'correction' AND (p_montant IS NULL OR p_montant < 0 OR jsonb_typeof(p_produits) <> 'array')) THEN
    RAISE EXCEPTION 'Données de commande invalides';
  END IF;

  SELECT to_jsonb(c) INTO avant FROM public.commandes AS c
  WHERE c.company_id = p_company_id AND c.id = p_commande_id FOR UPDATE;
  IF avant IS DISTINCT FROM p_commande_avant THEN
    RAISE EXCEPTION 'La commande a changé ou est introuvable. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  IF p_delta <> 0 THEN
    UPDATE public.bandes AS b SET nombre_actuel = b.nombre_actuel - p_delta, updated_at = now()
    WHERE b.company_id = p_company_id AND b.id = p_bande_id
      AND b.nombre_actuel - p_delta >= 0
      AND b.nombre_actuel - p_delta <= b.nombre_initial - b.mortalite_totale;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Bande introuvable ou effectif insuffisant pour cette opération' USING ERRCODE = '40001';
    END IF;
  END IF;

  IF p_finance IS NOT NULL THEN
    SELECT array_agg(t.id) INTO ids FROM public.tresorerie_mouvements AS t
    WHERE t.company_id = p_company_id
      AND (t.id::text = avant->>'dernier_mouvement_tresorerie_id'
        OR t.externe_cle = 'commande:' || p_commande_id::text || ':payee');
    IF COALESCE(array_length(ids, 1), 0) > 1 THEN
      RAISE EXCEPTION 'Plusieurs encaissements sont liés à cette commande. Vérifiez la trésorerie.';
    END IF;
    IF array_length(ids, 1) = 1 THEN
      SELECT * INTO mouvement FROM public.tresorerie_mouvements
      WHERE company_id = p_company_id AND id = ids[1] FOR UPDATE;
      IF mouvement.source <> 'vente' OR mouvement.nature <> 'entree'
         OR (p_mode = 'paiement' AND mouvement.montant <> (p_finance->>'montant')::numeric) THEN
        RAISE EXCEPTION 'L’encaissement existant ne correspond pas à cette commande. Vérifiez la trésorerie.';
      END IF;
      mouvement_id := mouvement.id;
      IF p_mode = 'correction' THEN
        UPDATE public.tresorerie_mouvements
        SET montant = (p_finance->>'montant')::numeric,
            reference_type = 'Commande', reference_id = p_commande_id::text
        WHERE company_id = p_company_id AND id = mouvement_id;
      END IF;
    ELSIF (p_finance->>'montant')::numeric > 0 THEN
      mouvement_id := public.inserer_tresorerie_atomique(p_company_id, p_finance);
    END IF;
  END IF;

  UPDATE public.commandes AS c SET
    statut = CASE WHEN p_mode = 'paiement' THEN 'payee' ELSE c.statut END,
    produits = CASE WHEN p_mode = 'correction' THEN p_produits ELSE c.produits END,
    montant_total = COALESCE(p_montant, c.montant_total),
    historique_actions = p_historique,
    vente_comptabilisee = CASE WHEN p_mode = 'paiement' OR mouvement_id IS NOT NULL THEN true ELSE c.vente_comptabilisee END,
    dernier_mouvement_tresorerie_id = COALESCE(mouvement_id::text, c.dernier_mouvement_tresorerie_id),
    updated_at = now()
  WHERE c.company_id = p_company_id AND c.id = p_commande_id
  RETURNING to_jsonb(c) INTO commande_modifiee;
  RETURN commande_modifiee;
END;
$$;

REVOKE ALL ON FUNCTION public.inserer_tresorerie_atomique(uuid, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enregistrer_mouvement_stock_atomique(uuid, uuid, jsonb, numeric, numeric, jsonb, numeric, numeric, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enregistrer_mouvement_cheptel_atomique(uuid, uuid, jsonb, integer, jsonb, integer, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enregistrer_commande_atomique(uuid, uuid, jsonb, text, jsonb, numeric, jsonb, uuid, integer, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.inserer_tresorerie_atomique(uuid, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.enregistrer_mouvement_stock_atomique(uuid, uuid, jsonb, numeric, numeric, jsonb, numeric, numeric, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.enregistrer_mouvement_cheptel_atomique(uuid, uuid, jsonb, integer, jsonb, integer, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.enregistrer_commande_atomique(uuid, uuid, jsonb, text, jsonb, numeric, jsonb, uuid, integer, jsonb) TO service_role;
