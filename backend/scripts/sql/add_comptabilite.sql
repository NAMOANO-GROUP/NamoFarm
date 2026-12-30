-- À exécuter dans Supabase (après add_mouvements_atomiques.sql) avant de déployer le backend.
CREATE TABLE IF NOT EXISTS public.compta_parametres (
  company_id uuid PRIMARY KEY,
  valeurs jsonb NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.compta_factures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  annee integer NOT NULL,
  sequence integer NOT NULL CHECK (sequence > 0),
  numero text NOT NULL,
  commande_id uuid,
  date_facture date NOT NULL,
  date_echeance date NOT NULL CHECK (date_echeance >= date_facture),
  contenu jsonb NOT NULL,
  total_ht numeric(14,2) NOT NULL CHECK (total_ht >= 0),
  taux_tva numeric(5,2) NOT NULL DEFAULT 0 CHECK (taux_tva >= 0),
  montant_tva numeric(14,2) NOT NULL DEFAULT 0 CHECK (montant_tva >= 0),
  total_ttc numeric(14,2) NOT NULL CHECK (total_ttc > 0),
  statut text NOT NULL DEFAULT 'emise' CHECK (statut IN ('emise', 'annulee')),
  motif_annulation text,
  annulee_le timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (company_id, annee, sequence)
);
CREATE UNIQUE INDEX IF NOT EXISTS compta_factures_commande_idx
  ON public.compta_factures(company_id, commande_id) WHERE statut = 'emise';

CREATE TABLE IF NOT EXISTS public.compta_ecritures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  journal text NOT NULL CHECK (journal IN ('VE', 'AC', 'CA', 'OD')),
  date_ecriture date NOT NULL,
  libelle text NOT NULL,
  piece text NOT NULL DEFAULT '',
  origine_cle text,
  statut text NOT NULL DEFAULT 'brouillon' CHECK (statut IN ('brouillon', 'validee', 'ignoree')),
  lignes jsonb NOT NULL CHECK (jsonb_typeof(lignes) = 'array'),
  modifiee boolean NOT NULL DEFAULT false,
  revision integer NOT NULL DEFAULT 1,
  numero integer,
  validee_le timestamptz,
  validee_par text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS compta_ecritures_origine_idx
  ON public.compta_ecritures(company_id, origine_cle) WHERE origine_cle IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS compta_ecritures_numero_idx
  ON public.compta_ecritures(company_id, numero) WHERE numero IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.compta_dettes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  fournisseur text NOT NULL CHECK (length(trim(fournisseur)) > 0),
  libelle text NOT NULL CHECK (length(trim(libelle)) > 0),
  piece text NOT NULL DEFAULT '',
  montant numeric(14,2) NOT NULL CHECK (montant > 0),
  date_dette date NOT NULL,
  date_echeance date NOT NULL CHECK (date_echeance >= date_dette),
  compte_charge text NOT NULL,
  statut text NOT NULL DEFAULT 'ouverte' CHECK (statut IN ('ouverte', 'annulee')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.compta_reglements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  dette_id uuid NOT NULL REFERENCES public.compta_dettes(id),
  montant numeric(14,2) NOT NULL CHECK (montant > 0),
  date_reglement date NOT NULL,
  mouvement_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Une facture émise ne se modifie ni ne s'efface : elle peut seulement être annulée.
CREATE OR REPLACE FUNCTION public.compta_proteger_facture()
RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Une facture ne peut pas être supprimée';
  END IF;
  IF OLD.statut <> 'emise' OR NEW.statut <> 'annulee'
     OR (to_jsonb(NEW) - ARRAY['statut', 'motif_annulation', 'annulee_le'])
        IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['statut', 'motif_annulation', 'annulee_le']) THEN
    RAISE EXCEPTION 'Une facture émise ne peut pas être modifiée';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS compta_factures_protection ON public.compta_factures;
CREATE TRIGGER compta_factures_protection BEFORE UPDATE OR DELETE ON public.compta_factures
  FOR EACH ROW EXECUTE FUNCTION public.compta_proteger_facture();

-- Une écriture validée est figée et doit être équilibrée.
CREATE OR REPLACE FUNCTION public.compta_proteger_ecriture()
RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
DECLARE
  total_debit numeric;
  total_credit numeric;
BEGIN
  IF TG_OP <> 'INSERT' AND OLD.statut = 'validee' THEN
    RAISE EXCEPTION 'Une écriture validée ne peut pas être modifiée ni supprimée';
  END IF;
  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  IF NEW.statut = 'validee' THEN
    SELECT COALESCE(SUM((l->>'debit')::numeric), 0), COALESCE(SUM((l->>'credit')::numeric), 0)
      INTO total_debit, total_credit FROM jsonb_array_elements(NEW.lignes) AS l;
    IF total_debit <= 0 OR total_debit <> total_credit THEN
      RAISE EXCEPTION 'Écriture déséquilibrée';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS compta_ecritures_protection ON public.compta_ecritures;
CREATE TRIGGER compta_ecritures_protection BEFORE INSERT OR UPDATE OR DELETE ON public.compta_ecritures
  FOR EACH ROW EXECUTE FUNCTION public.compta_proteger_ecriture();

-- Numérotation continue par année, sans trou ni doublon même avec deux utilisateurs.
CREATE OR REPLACE FUNCTION public.compta_emettre_facture(p_company_id uuid, p_facture jsonb, p_prefixe text)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp AS $$
DECLARE
  v_date date := (p_facture->>'date_facture')::date;
  v_annee integer := EXTRACT(year FROM (p_facture->>'date_facture')::date);
  v_sequence integer;
  v_facture jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('compta_factures:' || p_company_id::text));
  IF EXISTS (SELECT 1 FROM public.compta_factures
             WHERE company_id = p_company_id AND date_facture > v_date) THEN
    RAISE EXCEPTION 'Une facture plus récente existe : la date doit suivre la numérotation';
  END IF;
  SELECT COALESCE(MAX(sequence), 0) + 1 INTO v_sequence
    FROM public.compta_factures WHERE company_id = p_company_id AND annee = v_annee;
  INSERT INTO public.compta_factures AS f
    (company_id, annee, sequence, numero, commande_id, date_facture, date_echeance, contenu,
     total_ht, taux_tva, montant_tva, total_ttc)
  VALUES
    (p_company_id, v_annee, v_sequence,
     p_prefixe || '-' || v_annee || '-' || lpad(v_sequence::text, greatest(4, length(v_sequence::text)), '0'),
     (p_facture->>'commande_id')::uuid, v_date, (p_facture->>'date_echeance')::date, p_facture->'contenu',
     (p_facture->>'total_ht')::numeric, (p_facture->>'taux_tva')::numeric,
     (p_facture->>'montant_tva')::numeric, (p_facture->>'total_ttc')::numeric)
  RETURNING to_jsonb(f) INTO v_facture;
  RETURN v_facture;
END;
$$;

CREATE OR REPLACE FUNCTION public.compta_valider_ecriture(p_company_id uuid, p_id uuid, p_revision integer, p_auteur text)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp AS $$
DECLARE
  v_ecriture jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('compta_ecritures:' || p_company_id::text));
  UPDATE public.compta_ecritures AS e SET
    statut = 'validee',
    numero = (SELECT COALESCE(MAX(numero), 0) + 1 FROM public.compta_ecritures WHERE company_id = p_company_id),
    validee_le = now(), validee_par = p_auteur, revision = e.revision + 1, updated_at = now()
  WHERE e.company_id = p_company_id AND e.id = p_id AND e.statut = 'brouillon' AND e.revision = p_revision
  RETURNING to_jsonb(e) INTO v_ecriture;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'L’écriture a changé. Actualisez puis réessayez.' USING ERRCODE = '40001';
  END IF;
  RETURN v_ecriture;
END;
$$;

-- Règlement d'une dette saisi par l'utilisateur : la sortie de caisse et le règlement sont indissociables.
CREATE OR REPLACE FUNCTION public.compta_regler_dette(p_company_id uuid, p_dette_id uuid, p_montant numeric, p_date date, p_finance jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = public, pg_temp AS $$
DECLARE
  v_dette public.compta_dettes%ROWTYPE;
  v_regle numeric;
  v_mouvement uuid;
  v_reglement jsonb;
BEGIN
  SELECT * INTO v_dette FROM public.compta_dettes
    WHERE company_id = p_company_id AND id = p_dette_id FOR UPDATE;
  IF NOT FOUND OR v_dette.statut <> 'ouverte' THEN
    RAISE EXCEPTION 'Dette introuvable ou annulée' USING ERRCODE = '40001';
  END IF;
  SELECT COALESCE(SUM(montant), 0) INTO v_regle FROM public.compta_reglements
    WHERE company_id = p_company_id AND dette_id = p_dette_id;
  IF p_montant IS NULL OR p_montant <= 0 OR v_regle + p_montant > v_dette.montant THEN
    RAISE EXCEPTION 'Le règlement dépasse le reste à payer' USING ERRCODE = '40001';
  END IF;
  v_mouvement := public.inserer_tresorerie_atomique(p_company_id, p_finance);
  INSERT INTO public.compta_reglements AS r (company_id, dette_id, montant, date_reglement, mouvement_id)
  VALUES (p_company_id, p_dette_id, p_montant, p_date, v_mouvement)
  RETURNING to_jsonb(r) INTO v_reglement;
  RETURN v_reglement;
END;
$$;

ALTER TABLE public.compta_parametres ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.compta_factures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.compta_ecritures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.compta_dettes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.compta_reglements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.compta_parametres, public.compta_factures, public.compta_ecritures,
  public.compta_dettes, public.compta_reglements FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.compta_parametres, public.compta_factures, public.compta_dettes TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.compta_ecritures TO service_role;
GRANT SELECT, INSERT ON public.compta_reglements TO service_role;

REVOKE ALL ON FUNCTION public.compta_emettre_facture(uuid, jsonb, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.compta_valider_ecriture(uuid, uuid, integer, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.compta_regler_dette(uuid, uuid, numeric, date, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.compta_emettre_facture(uuid, jsonb, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.compta_valider_ecriture(uuid, uuid, integer, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.compta_regler_dette(uuid, uuid, numeric, date, jsonb) TO service_role;
