-- 00016_insert_rls_policies.sql
-- Who may add rows to profiles, organizations and league_settings.

-- C4, C5. Nobody inserts profiles or organizations directly. A row policy can
-- check whose row it is but not what the columns say, so allowing it would let
-- a new user add their own profile with is_super_admin = true, or a league
-- already marked as paid. Signup uses create_org_with_admin, and other sign-ins
-- use ensure_profile (00023); both run with their own rights.
REVOKE INSERT ON public.profiles, public.organizations FROM anon, authenticated;
DROP POLICY IF EXISTS "profiles_insert" ON public.profiles;
DROP POLICY IF EXISTS "orgs_insert" ON public.organizations;

-- C6. league_settings INSERT: only that league's admins
DROP POLICY IF EXISTS "league_settings_insert" ON public.league_settings;
CREATE POLICY "league_settings_insert" ON public.league_settings FOR INSERT WITH CHECK (
  org_id = auth_org_id() AND auth_org_role() = 'admin'
);
