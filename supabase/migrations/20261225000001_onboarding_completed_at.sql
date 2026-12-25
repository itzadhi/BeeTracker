-- Task 1: Server-side onboarding completion timestamp (non-destructive, idempotent).
-- Prevents reinstalls, cleared app data, or second devices from re-showing full onboarding.

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS onboarding_completed_at TIMESTAMPTZ;

UPDATE public.profiles p
SET
  onboarding_completed = TRUE,
  onboarding_completed_at = COALESCE(p.onboarding_completed_at, now())
WHERE
  p.onboarding_completed_at IS NULL
  AND (
    p.onboarding_completed = TRUE
    OR COALESCE(trim(p.display_name), '') <> ''
    OR EXISTS (SELECT 1 FROM public.accounts a WHERE a.user_id = p.id)
    OR EXISTS (SELECT 1 FROM public.categories c WHERE c.user_id = p.id)
    OR EXISTS (SELECT 1 FROM public.transactions t WHERE t.user_id = p.id)
  );
