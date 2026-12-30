-- À exécuter avant le déploiement du backend RH.
CREATE TABLE IF NOT EXISTS public.rh_employes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  nom text NOT NULL CHECK (length(trim(nom)) > 0),
  prenom text NOT NULL CHECK (length(trim(prenom)) > 0),
  poste text NOT NULL DEFAULT '',
  telephone text NOT NULL DEFAULT '',
  date_embauche date NOT NULL,
  revision integer NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (company_id, id)
);
ALTER TABLE public.rh_employes ADD COLUMN IF NOT EXISTS revision integer NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS public.rh_paies (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employe_id uuid NOT NULL,
  mois date NOT NULL CHECK (EXTRACT(day FROM mois) = 1),
  salaire_base numeric(14,2) NOT NULL CHECK (salaire_base >= 0),
  primes numeric(14,2) NOT NULL CHECK (primes >= 0),
  retenues numeric(14,2) NOT NULL CHECK (retenues >= 0 AND retenues <= salaire_base + primes),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (company_id, employe_id) REFERENCES public.rh_employes(company_id, id),
  UNIQUE (company_id, employe_id, mois)
);

-- Automatisation : valeurs fixes du salarié, brouillons, cotisations, congés et RTT.
ALTER TABLE public.rh_employes
  ADD COLUMN IF NOT EXISTS salaire_base numeric(14,2) CHECK (salaire_base >= 0),
  ADD COLUMN IF NOT EXISTS primes_fixes numeric(14,2) NOT NULL DEFAULT 0 CHECK (primes_fixes >= 0),
  ADD COLUMN IF NOT EXISTS retenues_fixes numeric(14,2) NOT NULL DEFAULT 0 CHECK (retenues_fixes >= 0),
  ADD COLUMN IF NOT EXISTS charges integer NOT NULL DEFAULT 0 CHECK (charges >= 0),
  ADD COLUMN IF NOT EXISTS cadre boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS date_sortie date,
  ADD COLUMN IF NOT EXISTS paie_depuis date;

ALTER TABLE public.rh_paies
  ADD COLUMN IF NOT EXISTS statut text NOT NULL DEFAULT 'brouillon' CHECK (statut IN ('brouillon', 'validee')),
  ADD COLUMN IF NOT EXISTS revision integer NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS cnss_salariale numeric(14,2),
  ADD COLUMN IF NOT EXISTS cnss_patronale numeric(14,2),
  ADD COLUMN IF NOT EXISTS iuts numeric(14,2);

CREATE TABLE IF NOT EXISTS public.rh_parametres (
  company_id uuid PRIMARY KEY,
  valeurs jsonb NOT NULL,
  verifie boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Journal sans suppression : seq empêche deux saisies simultanées de dépenser le même solde.
CREATE TABLE IF NOT EXISTS public.rh_evenements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  employe_id uuid NOT NULL,
  seq integer NOT NULL,
  type text NOT NULL CHECK (type IN ('conge', 'rtt', 'absence_non_payee', 'dimanche_travaille', 'annulation')),
  date_debut date NOT NULL,
  date_fin date NOT NULL CHECK (date_fin >= date_debut),
  annule_id uuid REFERENCES public.rh_evenements(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (company_id, employe_id) REFERENCES public.rh_employes(company_id, id),
  UNIQUE (company_id, employe_id, seq)
);
ALTER TABLE public.rh_parametres ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rh_evenements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.rh_parametres, public.rh_evenements FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.rh_parametres TO service_role;
GRANT SELECT, INSERT ON public.rh_evenements TO service_role;

CREATE INDEX IF NOT EXISTS rh_employes_company_idx ON public.rh_employes(company_id);
CREATE INDEX IF NOT EXISTS rh_paies_company_idx ON public.rh_paies(company_id);
ALTER TABLE public.rh_employes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rh_paies ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.rh_employes, public.rh_paies FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.rh_employes, public.rh_paies TO service_role;
