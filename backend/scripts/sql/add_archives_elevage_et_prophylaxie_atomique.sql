-- À exécuter dans Supabase après add_mouvements_atomiques.sql et avant le déploiement.
ALTER TABLE public.bandes ADD COLUMN IF NOT EXISTS est_archive boolean NOT NULL DEFAULT false;
ALTER TABLE public.cheptels ADD COLUMN IF NOT EXISTS est_archive boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.enregistrer_evenements_bande_atomique(
  p_company_id uuid, p_bande_id uuid, p_evenements_avant jsonb, p_evenements_apres jsonb,
  p_stock_id uuid, p_quantite_avant numeric, p_mouvements_avant jsonb, p_prix_avant numeric,
  p_quantite_apres numeric, p_mouvements_apres jsonb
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
    RAISE EXCEPTION 'Événements invalides';
  END IF;
  IF p_stock_id IS NOT NULL THEN
    IF p_quantite_apres IS NULL OR p_quantite_apres < 0 OR p_mouvements_apres IS NULL
       OR jsonb_typeof(p_mouvements_apres) <> 'array' THEN
      RAISE EXCEPTION 'Données de stock invalides';
    END IF;
    UPDATE public.stocks SET quantite_actuelle = p_quantite_apres,
      mouvements = p_mouvements_apres, updated_at = now()
    WHERE company_id = p_company_id AND id = p_stock_id AND NOT est_archive
      AND quantite_actuelle IS NOT DISTINCT FROM p_quantite_avant
      AND mouvements IS NOT DISTINCT FROM p_mouvements_avant
      AND prix_unitaire IS NOT DISTINCT FROM p_prix_avant;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Le stock a changé ou est archivé. Actualisez puis réessayez.' USING ERRCODE = '40001';
    END IF;
  END IF;
  UPDATE public.bandes SET evenements_previsionnels = p_evenements_apres, updated_at = now()
  WHERE company_id = p_company_id AND id = p_bande_id AND NOT est_archive
    AND evenements_previsionnels IS NOT DISTINCT FROM p_evenements_avant
  RETURNING * INTO bande_modifiee;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Les tâches de la bande ont changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  RETURN to_jsonb(bande_modifiee);
END;
$$;

CREATE OR REPLACE FUNCTION public.archiver_cheptel_atomique(
  p_company_id uuid, p_cheptel_id uuid, p_mouvements_avant jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  cheptel_modifie public.cheptels%ROWTYPE;
BEGIN
  UPDATE public.cheptels SET est_archive = true, updated_at = now()
  WHERE company_id = p_company_id AND id = p_cheptel_id AND effectif_actuel = 0
    AND mouvements IS NOT DISTINCT FROM p_mouvements_avant
  RETURNING * INTO cheptel_modifie;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Le troupeau a changé, contient encore des animaux ou est introuvable.' USING ERRCODE = '40001';
  END IF;
  RETURN to_jsonb(cheptel_modifie);
END;
$$;

CREATE OR REPLACE FUNCTION public.enregistrer_mouvement_cheptel_atomique(
  p_company_id uuid, p_cheptel_id uuid, p_mouvements_avant jsonb,
  p_effectif_avant integer, p_mouvements_apres jsonb, p_effectif_apres integer, p_finance jsonb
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
  WHERE c.company_id = p_company_id AND c.id = p_cheptel_id AND NOT c.est_archive
    AND c.mouvements IS NOT DISTINCT FROM p_mouvements_avant
    AND c.effectif_actuel IS NOT DISTINCT FROM p_effectif_avant
  RETURNING to_jsonb(c) INTO cheptel_modifie;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Le troupeau a changé ou est archivé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  IF p_finance IS NOT NULL THEN
    PERFORM public.inserer_tresorerie_atomique(p_company_id, p_finance);
  END IF;
  RETURN cheptel_modifie;
END;
$$;

REVOKE ALL ON FUNCTION public.enregistrer_evenements_bande_atomique(uuid, uuid, jsonb, jsonb, uuid, numeric, jsonb, numeric, numeric, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.archiver_cheptel_atomique(uuid, uuid, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enregistrer_mouvement_cheptel_atomique(uuid, uuid, jsonb, integer, jsonb, integer, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.enregistrer_evenements_bande_atomique(uuid, uuid, jsonb, jsonb, uuid, numeric, jsonb, numeric, numeric, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.archiver_cheptel_atomique(uuid, uuid, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.enregistrer_mouvement_cheptel_atomique(uuid, uuid, jsonb, integer, jsonb, integer, jsonb) TO service_role;
