-- À exécuter après add_mouvements_atomiques.sql et avant le déploiement du backend.
CREATE TABLE IF NOT EXISTS public.mouvements_stock_planifies (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL REFERENCES public.entreprises(id) ON DELETE RESTRICT,
  stock_id uuid NOT NULL REFERENCES public.stocks(id) ON DELETE RESTRICT,
  nom_stock text NOT NULL,
  date_prevue timestamptz NOT NULL,
  mouvement jsonb NOT NULL,
  prix_unitaire numeric,
  finance jsonb,
  statut text NOT NULL DEFAULT 'planifie' CHECK (statut IN ('planifie', 'applique', 'erreur', 'annule')),
  erreur text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS mouvements_stock_planifies_echeance
  ON public.mouvements_stock_planifies(company_id, date_prevue) WHERE statut = 'planifie';
ALTER TABLE public.mouvements_stock_planifies ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.mouvements_stock_planifies FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.mouvements_stock_planifies TO service_role;

CREATE OR REPLACE FUNCTION public.planifier_mouvement_stock(
  p_company_id uuid, p_stock_id uuid, p_date_prevue timestamptz, p_mouvement jsonb,
  p_prix_unitaire numeric, p_finance jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  stock public.stocks%ROWTYPE;
  planifie public.mouvements_stock_planifies%ROWTYPE;
BEGIN
  IF p_date_prevue IS NULL OR p_date_prevue <= now() OR p_mouvement IS NULL OR jsonb_typeof(p_mouvement) <> 'object'
     OR p_mouvement->>'type' IS NULL OR p_mouvement->>'type' NOT IN ('entree', 'sortie')
     OR p_mouvement->>'_id' IS NULL OR p_mouvement->>'quantite' IS NULL OR (p_mouvement->>'quantite')::numeric < 0 THEN
    RAISE EXCEPTION 'Mouvement planifié invalide';
  END IF;
  SELECT * INTO stock FROM public.stocks WHERE company_id = p_company_id AND id = p_stock_id FOR UPDATE;
  IF NOT FOUND OR stock.est_archive THEN
    RAISE EXCEPTION 'Stock introuvable ou archivé' USING ERRCODE = '40001';
  END IF;
  INSERT INTO public.mouvements_stock_planifies(company_id, stock_id, nom_stock, date_prevue, mouvement, prix_unitaire, finance)
    VALUES (p_company_id, p_stock_id, stock.nom, p_date_prevue, p_mouvement, p_prix_unitaire, p_finance)
    RETURNING * INTO planifie;
  RETURN to_jsonb(planifie);
END;
$$;

CREATE OR REPLACE FUNCTION public.appliquer_mouvement_stock_planifie(
  p_company_id uuid, p_planifie_id uuid, p_stock_id uuid,
  p_mouvements_avant jsonb, p_quantite_avant numeric, p_prix_avant numeric,
  p_mouvements_apres jsonb, p_quantite_apres numeric, p_prix_apres numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  stock public.stocks%ROWTYPE;
  planifie public.mouvements_stock_planifies%ROWTYPE;
BEGIN
  SELECT * INTO stock FROM public.stocks WHERE company_id = p_company_id AND id = p_stock_id FOR UPDATE;
  SELECT * INTO planifie FROM public.mouvements_stock_planifies
    WHERE company_id = p_company_id AND id = p_planifie_id AND stock_id = p_stock_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('statut', 'deja_traite');
  END IF;
  IF planifie.statut <> 'planifie' THEN
    RETURN jsonb_build_object('statut', planifie.statut);
  END IF;
  IF planifie.date_prevue > now() THEN
    RAISE EXCEPTION 'Mouvement non encore échu' USING ERRCODE = '40001';
  END IF;
  IF stock.id IS NULL OR stock.est_archive OR stock.mouvements IS DISTINCT FROM p_mouvements_avant
     OR stock.quantite_actuelle IS DISTINCT FROM p_quantite_avant OR stock.prix_unitaire IS DISTINCT FROM p_prix_avant THEN
    RAISE EXCEPTION 'Le stock a changé ou est indisponible. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  IF p_quantite_apres IS NULL OR p_quantite_apres < 0 OR p_mouvements_apres IS NULL
     OR jsonb_typeof(p_mouvements_apres) <> 'array'
     OR p_mouvements_apres <> COALESCE(p_mouvements_avant, '[]'::jsonb) || jsonb_build_array(planifie.mouvement) THEN
    RAISE EXCEPTION 'Données de mouvement planifié invalides';
  END IF;
  UPDATE public.stocks SET mouvements = p_mouvements_apres, quantite_actuelle = p_quantite_apres,
    prix_unitaire = p_prix_apres, updated_at = now()
    WHERE company_id = p_company_id AND id = p_stock_id;
  IF planifie.finance IS NOT NULL THEN
    PERFORM public.inserer_tresorerie_atomique(p_company_id, planifie.finance);
  END IF;
  UPDATE public.mouvements_stock_planifies SET statut = 'applique', erreur = NULL, updated_at = now()
    WHERE company_id = p_company_id AND id = p_planifie_id;
  RETURN jsonb_build_object('statut', 'applique');
END;
$$;

REVOKE ALL ON FUNCTION public.planifier_mouvement_stock(uuid, uuid, timestamptz, jsonb, numeric, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.appliquer_mouvement_stock_planifie(uuid, uuid, uuid, jsonb, numeric, numeric, jsonb, numeric, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.planifier_mouvement_stock(uuid, uuid, timestamptz, jsonb, numeric, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.appliquer_mouvement_stock_planifie(uuid, uuid, uuid, jsonb, numeric, numeric, jsonb, numeric, numeric) TO service_role;
