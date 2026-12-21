-- Fix Supabase Security Advisor lints:
-- 1. Pin search_path on set_updated_at()
-- 2. Revoke public/anon RPC execution on SECURITY DEFINER functions

CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.is_ledger_member(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_edit_ledger(UUID) FROM PUBLIC, anon;
