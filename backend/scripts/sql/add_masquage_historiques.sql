-- À exécuter avant le déploiement du backend. Aucune commande ni aucun mouvement n'est supprimé.
ALTER TABLE public.commandes ADD COLUMN IF NOT EXISTS historique_masque boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.masquer_historique_stock(p_company_id uuid, p_stock_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  stock_modifie public.stocks%ROWTYPE;
BEGIN
  UPDATE public.stocks AS s
  SET mouvements = (
        SELECT COALESCE(jsonb_agg(
          CASE WHEN jsonb_typeof(m.element) = 'object'
            THEN m.element || '{"historiqueMasque": true}'::jsonb
            ELSE m.element END ORDER BY m.position
        ), '[]'::jsonb)
        FROM jsonb_array_elements(s.mouvements) WITH ORDINALITY AS m(element, position)
      ),
      updated_at = now()
  WHERE s.company_id = p_company_id AND s.id = p_stock_id
  RETURNING s.* INTO stock_modifie;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Stock introuvable' USING ERRCODE = 'P0002';
  END IF;
  RETURN to_jsonb(stock_modifie);
END;
$$;

REVOKE ALL ON FUNCTION public.masquer_historique_stock(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.masquer_historique_stock(uuid, uuid) TO service_role;
