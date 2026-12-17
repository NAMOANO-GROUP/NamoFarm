-- À exécuter dans le SQL Editor de Supabase avant de déployer le backend.
-- Les deux mises à jour sont annulées ensemble en cas d'erreur ou de conflit.
CREATE OR REPLACE FUNCTION public.corriger_suivi_bande_atomique(
  p_company_id uuid,
  p_bande_id uuid,
  p_suivi_avant jsonb,
  p_initial_avant integer,
  p_nombre_avant integer,
  p_mortalite_avant integer,
  p_suivi_apres jsonb,
  p_nombre_apres integer,
  p_mortalite_apres integer,
  p_stock_id uuid,
  p_stock_quantite_avant numeric,
  p_stock_mouvements_avant jsonb,
  p_stock_quantite_apres numeric,
  p_stock_mouvements_apres jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  bande_modifiee public.bandes%ROWTYPE;
BEGIN
  IF p_suivi_apres IS NULL OR jsonb_typeof(p_suivi_apres) <> 'array'
     OR p_nombre_apres IS NULL OR p_mortalite_apres IS NULL
     OR p_nombre_apres < 0 OR p_mortalite_apres < 0
     OR p_nombre_apres + p_mortalite_apres > p_initial_avant THEN
    RAISE EXCEPTION 'Données de suivi invalides';
  END IF;

  IF p_stock_id IS NOT NULL THEN
    IF p_stock_quantite_apres IS NULL OR p_stock_quantite_apres < 0
       OR p_stock_mouvements_apres IS NULL
       OR jsonb_typeof(p_stock_mouvements_apres) <> 'array' THEN
      RAISE EXCEPTION 'Données de stock invalides';
    END IF;

    UPDATE public.stocks
    SET quantite_actuelle = p_stock_quantite_apres,
        mouvements = p_stock_mouvements_apres,
        updated_at = now()
    WHERE company_id = p_company_id AND id = p_stock_id
      AND quantite_actuelle IS NOT DISTINCT FROM p_stock_quantite_avant
      AND mouvements IS NOT DISTINCT FROM p_stock_mouvements_avant;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Le stock a changé ou est introuvable. Actualisez puis réessayez.'
        USING ERRCODE = '40001';
    END IF;
  END IF;

  UPDATE public.bandes
  SET suivi_journalier = p_suivi_apres,
      nombre_actuel = p_nombre_apres,
      mortalite_totale = p_mortalite_apres,
      updated_at = now()
  WHERE company_id = p_company_id AND id = p_bande_id
    AND suivi_journalier IS NOT DISTINCT FROM p_suivi_avant
    AND nombre_initial IS NOT DISTINCT FROM p_initial_avant
    AND nombre_actuel IS NOT DISTINCT FROM p_nombre_avant
    AND mortalite_totale IS NOT DISTINCT FROM p_mortalite_avant
  RETURNING * INTO bande_modifiee;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'La bande a changé ou est introuvable. Actualisez puis réessayez.'
      USING ERRCODE = '40001';
  END IF;
  RETURN to_jsonb(bande_modifiee);
END;
$$;

REVOKE ALL ON FUNCTION public.corriger_suivi_bande_atomique(uuid, uuid, jsonb, integer, integer, integer, jsonb, integer, integer, uuid, numeric, jsonb, numeric, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.corriger_suivi_bande_atomique(uuid, uuid, jsonb, integer, integer, integer, jsonb, integer, integer, uuid, numeric, jsonb, numeric, jsonb) TO service_role;
