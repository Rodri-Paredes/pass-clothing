BEGIN;
CREATE OR REPLACE FUNCTION public.erp_is_staff()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (SELECT 1 FROM public.users u WHERE u.id=auth.uid());
$$;
REVOKE ALL ON FUNCTION public.erp_is_staff() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.erp_is_staff() TO authenticated;

CREATE OR REPLACE FUNCTION public.erp_guard_staff_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF current_setting('role',true) NOT IN ('anon','authenticated') THEN RETURN NEW; END IF;
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Autenticación requerida'; END IF;
  IF public.crew_is_admin() THEN RETURN NEW; END IF;
  IF TG_OP='INSERT' THEN RAISE EXCEPTION 'Solo un administrador puede crear usuarios del ERP'; END IF;
  IF OLD.id IS DISTINCT FROM auth.uid() OR NEW.id IS DISTINCT FROM OLD.id
     OR NEW.name IS DISTINCT FROM OLD.name OR NEW.email IS DISTINCT FROM OLD.email
     OR NEW.role IS DISTINCT FROM OLD.role OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Solo un administrador puede modificar datos o roles';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.erp_guard_staff_user() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER erp_guard_staff_user BEFORE INSERT OR UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.erp_guard_staff_user();

ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone can insert user profile" ON public.users;
DROP POLICY IF EXISTS "Users can update their own profile" ON public.users;
DROP POLICY IF EXISTS "Users read own profile, admins read all" ON public.users;
CREATE POLICY erp_staff_read ON public.users FOR SELECT TO authenticated USING (public.erp_is_staff());
CREATE POLICY erp_admin_insert ON public.users FOR INSERT TO authenticated WITH CHECK (public.crew_is_admin());
CREATE POLICY erp_staff_update ON public.users FOR UPDATE TO authenticated USING (id=auth.uid() OR public.crew_is_admin()) WITH CHECK (id=auth.uid() OR public.crew_is_admin());
CREATE POLICY erp_admin_delete ON public.users FOR DELETE TO authenticated USING (public.crew_is_admin());
REVOKE ALL ON TABLE public.users FROM PUBLIC, anon, authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE public.users TO authenticated;
COMMIT;
