-- À exécuter dans Supabase avant de déployer le backend.
ALTER TABLE public.clients ADD COLUMN IF NOT EXISTS est_archive boolean NOT NULL DEFAULT false;
