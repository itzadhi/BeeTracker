-- Non-destructive migration: add sync_id for idempotent multi-device sync/import,
-- add onboarding_completed to profiles, and improve handle_new_user metadata hydration.

ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS onboarding_completed BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE public.ledgers
    ADD COLUMN IF NOT EXISTS sync_id TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS idx_ledgers_owner_sync_id
    ON public.ledgers (owner_id, sync_id)
    WHERE sync_id IS NOT NULL;

ALTER TABLE public.accounts
    ADD COLUMN IF NOT EXISTS sync_id TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS idx_accounts_user_sync_id
    ON public.accounts (user_id, sync_id)
    WHERE sync_id IS NOT NULL;

ALTER TABLE public.categories
    ADD COLUMN IF NOT EXISTS sync_id TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS idx_categories_user_sync_id
    ON public.categories (user_id, sync_id)
    WHERE sync_id IS NOT NULL;

ALTER TABLE public.transactions
    ADD COLUMN IF NOT EXISTS sync_id TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS idx_transactions_user_sync_id
    ON public.transactions (user_id, sync_id)
    WHERE sync_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_display_name TEXT;
    v_avatar_url TEXT;
    v_completed BOOLEAN;
BEGIN
    v_display_name := NULLIF(trim(COALESCE(
        NEW.raw_user_meta_data->>'display_name',
        NEW.raw_user_meta_data->>'full_name',
        NEW.raw_user_meta_data->>'name',
        ''
    )), '');
    v_avatar_url := NULLIF(trim(COALESCE(
        NEW.raw_user_meta_data->>'avatar_url',
        NEW.raw_user_meta_data->>'picture',
        ''
    )), '');
    v_completed := COALESCE((NEW.raw_user_meta_data->>'onboarding_completed')::boolean, FALSE);

    INSERT INTO public.profiles (id, display_name, avatar_url, default_currency, onboarding_completed)
    VALUES (NEW.id, v_display_name, v_avatar_url, 'INR', v_completed)
    ON CONFLICT (id) DO UPDATE SET
        display_name = COALESCE(public.profiles.display_name, EXCLUDED.display_name),
        avatar_url = COALESCE(public.profiles.avatar_url, EXCLUDED.avatar_url);
    RETURN NEW;
END;
$$;
