-- À exécuter avant le déploiement. Les mouvements existants restent visibles.
ALTER TABLE public.tresorerie_mouvements
  ADD COLUMN IF NOT EXISTS historique_masque boolean NOT NULL DEFAULT false;

UPDATE public.tresorerie_mouvements
SET historique_masque = false
WHERE historique_masque IS NULL;

ALTER TABLE public.tresorerie_mouvements
  ALTER COLUMN historique_masque SET DEFAULT false,
  ALTER COLUMN historique_masque SET NOT NULL;
