-- BeeTracker Initial PostgreSQL Schema & Row Level Security (RLS)
-- Migration: 20261220000001_initial_schema.sql

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- Automatic updated_at trigger function
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

-- 1. User Profiles
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    display_name TEXT,
    avatar_url TEXT,
    default_currency TEXT NOT NULL DEFAULT 'USD' CHECK (char_length(default_currency) BETWEEN 3 AND 10),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TRIGGER trg_profiles_updated_at
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Automatically create profile on user signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    INSERT INTO public.profiles (id, display_name)
    VALUES (NEW.id, COALESCE(NEW.raw_user_meta_data->>'display_name', split_part(NEW.email, '@', 1)))
    ON CONFLICT (id) DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- 2. Ledgers
CREATE TABLE IF NOT EXISTS public.ledgers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(trim(name)) > 0 AND char_length(name) <= 100),
    currency TEXT NOT NULL DEFAULT 'USD' CHECK (char_length(currency) BETWEEN 3 AND 10),
    icon TEXT,
    is_shared BOOLEAN NOT NULL DEFAULT FALSE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ledgers_owner_id ON public.ledgers(owner_id);
CREATE INDEX IF NOT EXISTS idx_ledgers_updated_at ON public.ledgers(updated_at);

CREATE TRIGGER trg_ledgers_updated_at
    BEFORE UPDATE ON public.ledgers
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 3. Ledger Members (for shared ledgers)
CREATE TABLE IF NOT EXISTS public.ledger_members (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ledger_id UUID NOT NULL REFERENCES public.ledgers(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    role TEXT NOT NULL DEFAULT 'editor' CHECK (role IN ('owner', 'editor', 'viewer')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (ledger_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_ledger_members_user_id ON public.ledger_members(user_id);
CREATE INDEX IF NOT EXISTS idx_ledger_members_ledger_id ON public.ledger_members(ledger_id);

CREATE TRIGGER trg_ledger_members_updated_at
    BEFORE UPDATE ON public.ledger_members
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Helper functions for RLS (SECURITY DEFINER avoids recursive RLS evaluation)
CREATE OR REPLACE FUNCTION public.is_ledger_member(p_ledger_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.ledgers l
        WHERE l.id = p_ledger_id AND l.owner_id = auth.uid()
    ) OR EXISTS (
        SELECT 1 FROM public.ledger_members lm
        WHERE lm.ledger_id = p_ledger_id AND lm.user_id = auth.uid()
    );
$$;

CREATE OR REPLACE FUNCTION public.can_edit_ledger(p_ledger_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.ledgers l
        WHERE l.id = p_ledger_id AND l.owner_id = auth.uid()
    ) OR EXISTS (
        SELECT 1 FROM public.ledger_members lm
        WHERE lm.ledger_id = p_ledger_id
          AND lm.user_id = auth.uid()
          AND lm.role IN ('owner', 'editor')
    );
$$;

-- 4. Accounts
CREATE TABLE IF NOT EXISTS public.accounts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    ledger_id UUID NOT NULL REFERENCES public.ledgers(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(trim(name)) > 0 AND char_length(name) <= 100),
    type TEXT NOT NULL CHECK (type IN ('cash', 'bank', 'credit', 'ewallet', 'investment', 'other')),
    balance NUMERIC(18, 4) NOT NULL DEFAULT 0,
    currency TEXT NOT NULL DEFAULT 'USD',
    include_in_net_worth BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_accounts_ledger_id ON public.accounts(ledger_id);
CREATE INDEX IF NOT EXISTS idx_accounts_user_id ON public.accounts(user_id);

CREATE TRIGGER trg_accounts_updated_at
    BEFORE UPDATE ON public.accounts
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 5. Categories
CREATE TABLE IF NOT EXISTS public.categories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    ledger_id UUID REFERENCES public.ledgers(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(trim(name)) > 0 AND char_length(name) <= 80),
    kind TEXT NOT NULL CHECK (kind IN ('expense', 'income', 'transfer')),
    icon TEXT,
    color TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_categories_user_id ON public.categories(user_id);
CREATE INDEX IF NOT EXISTS idx_categories_ledger_id ON public.categories(ledger_id);

CREATE TRIGGER trg_categories_updated_at
    BEFORE UPDATE ON public.categories
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 6. Tags
CREATE TABLE IF NOT EXISTS public.tags (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    ledger_id UUID REFERENCES public.ledgers(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(trim(name)) > 0 AND char_length(name) <= 60),
    color TEXT,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_tags_user_id ON public.tags(user_id);

CREATE TRIGGER trg_tags_updated_at
    BEFORE UPDATE ON public.tags
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 7. Transactions
CREATE TABLE IF NOT EXISTS public.transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    ledger_id UUID NOT NULL REFERENCES public.ledgers(id) ON DELETE CASCADE,
    account_id UUID REFERENCES public.accounts(id) ON DELETE SET NULL,
    target_account_id UUID REFERENCES public.accounts(id) ON DELETE SET NULL,
    category_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
    type TEXT NOT NULL CHECK (type IN ('expense', 'income', 'transfer')),
    amount NUMERIC(18, 4) NOT NULL CHECK (amount >= 0),
    currency TEXT NOT NULL DEFAULT 'USD',
    note TEXT CHECK (note IS NULL OR char_length(note) <= 1000),
    occurred_at TIMESTAMPTZ NOT NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_transactions_ledger_occurred ON public.transactions(ledger_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_transactions_user_updated ON public.transactions(user_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_transactions_category ON public.transactions(category_id);

CREATE TRIGGER trg_transactions_updated_at
    BEFORE UPDATE ON public.transactions
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 8. Transaction Tags
CREATE TABLE IF NOT EXISTS public.transaction_tags (
    transaction_id UUID NOT NULL REFERENCES public.transactions(id) ON DELETE CASCADE,
    tag_id UUID NOT NULL REFERENCES public.tags(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (transaction_id, tag_id)
);

-- 9. Transaction Attachments
CREATE TABLE IF NOT EXISTS public.transaction_attachments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    transaction_id UUID NOT NULL REFERENCES public.transactions(id) ON DELETE CASCADE,
    storage_path TEXT NOT NULL,
    mime_type TEXT,
    byte_size BIGINT CHECK (byte_size IS NULL OR byte_size >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_attachments_tx_id ON public.transaction_attachments(transaction_id);

CREATE TRIGGER trg_attachments_updated_at
    BEFORE UPDATE ON public.transaction_attachments
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 10. Budgets
CREATE TABLE IF NOT EXISTS public.budgets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    ledger_id UUID NOT NULL REFERENCES public.ledgers(id) ON DELETE CASCADE,
    category_id UUID REFERENCES public.categories(id) ON DELETE CASCADE,
    period TEXT NOT NULL CHECK (period IN ('weekly', 'monthly', 'yearly')),
    amount NUMERIC(18, 4) NOT NULL CHECK (amount >= 0),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_budgets_ledger_id ON public.budgets(ledger_id);

CREATE TRIGGER trg_budgets_updated_at
    BEFORE UPDATE ON public.budgets
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 11. Recurring Transactions
CREATE TABLE IF NOT EXISTS public.recurring_transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    ledger_id UUID NOT NULL REFERENCES public.ledgers(id) ON DELETE CASCADE,
    account_id UUID REFERENCES public.accounts(id) ON DELETE SET NULL,
    category_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
    type TEXT NOT NULL CHECK (type IN ('expense', 'income', 'transfer')),
    amount NUMERIC(18, 4) NOT NULL CHECK (amount >= 0),
    note TEXT,
    rrule TEXT NOT NULL,
    next_run_at TIMESTAMPTZ NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_recurring_ledger_id ON public.recurring_transactions(ledger_id);

CREATE TRIGGER trg_recurring_updated_at
    BEFORE UPDATE ON public.recurring_transactions
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ============================================================================
-- ROW LEVEL SECURITY (RLS) POLICIES
-- ============================================================================

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ledgers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ledger_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tags ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transaction_tags ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transaction_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.budgets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recurring_transactions ENABLE ROW LEVEL SECURITY;

-- Profiles
CREATE POLICY "profiles_select_own" ON public.profiles
    FOR SELECT USING (auth.uid() = id);
CREATE POLICY "profiles_insert_own" ON public.profiles
    FOR INSERT WITH CHECK (auth.uid() = id);
CREATE POLICY "profiles_update_own" ON public.profiles
    FOR UPDATE USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

-- Ledgers
CREATE POLICY "ledgers_select_member" ON public.ledgers
    FOR SELECT USING (public.is_ledger_member(id));
CREATE POLICY "ledgers_insert_owner" ON public.ledgers
    FOR INSERT WITH CHECK (auth.uid() = owner_id);
CREATE POLICY "ledgers_update_owner" ON public.ledgers
    FOR UPDATE USING (auth.uid() = owner_id) WITH CHECK (auth.uid() = owner_id);
CREATE POLICY "ledgers_delete_owner" ON public.ledgers
    FOR DELETE USING (auth.uid() = owner_id);

-- Ledger Members
CREATE POLICY "ledger_members_select_member" ON public.ledger_members
    FOR SELECT USING (public.is_ledger_member(ledger_id));
CREATE POLICY "ledger_members_manage_owner" ON public.ledger_members
    FOR ALL USING (
        EXISTS (SELECT 1 FROM public.ledgers l WHERE l.id = ledger_id AND l.owner_id = auth.uid())
    ) WITH CHECK (
        EXISTS (SELECT 1 FROM public.ledgers l WHERE l.id = ledger_id AND l.owner_id = auth.uid())
    );

-- Accounts
CREATE POLICY "accounts_select_member" ON public.accounts
    FOR SELECT USING (public.is_ledger_member(ledger_id));
CREATE POLICY "accounts_insert_editor" ON public.accounts
    FOR INSERT WITH CHECK (auth.uid() = user_id AND public.can_edit_ledger(ledger_id));
CREATE POLICY "accounts_update_editor" ON public.accounts
    FOR UPDATE USING (public.can_edit_ledger(ledger_id)) WITH CHECK (public.can_edit_ledger(ledger_id));
CREATE POLICY "accounts_delete_editor" ON public.accounts
    FOR DELETE USING (public.can_edit_ledger(ledger_id));

-- Categories
CREATE POLICY "categories_select_own_or_member" ON public.categories
    FOR SELECT USING (auth.uid() = user_id OR (ledger_id IS NOT NULL AND public.is_ledger_member(ledger_id)));
CREATE POLICY "categories_insert_own" ON public.categories
    FOR INSERT WITH CHECK (auth.uid() = user_id AND (ledger_id IS NULL OR public.can_edit_ledger(ledger_id)));
CREATE POLICY "categories_update_own" ON public.categories
    FOR UPDATE USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
CREATE POLICY "categories_delete_own" ON public.categories
    FOR DELETE USING (auth.uid() = user_id);

-- Tags
CREATE POLICY "tags_select_own_or_member" ON public.tags
    FOR SELECT USING (auth.uid() = user_id OR (ledger_id IS NOT NULL AND public.is_ledger_member(ledger_id)));
CREATE POLICY "tags_insert_own" ON public.tags
    FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "tags_update_own" ON public.tags
    FOR UPDATE USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
CREATE POLICY "tags_delete_own" ON public.tags
    FOR DELETE USING (auth.uid() = user_id);

-- Transactions
CREATE POLICY "transactions_select_member" ON public.transactions
    FOR SELECT USING (public.is_ledger_member(ledger_id));
CREATE POLICY "transactions_insert_editor" ON public.transactions
    FOR INSERT WITH CHECK (auth.uid() = user_id AND public.can_edit_ledger(ledger_id));
CREATE POLICY "transactions_update_editor" ON public.transactions
    FOR UPDATE USING (public.can_edit_ledger(ledger_id)) WITH CHECK (public.can_edit_ledger(ledger_id));
CREATE POLICY "transactions_delete_editor" ON public.transactions
    FOR DELETE USING (public.can_edit_ledger(ledger_id));

-- Transaction Tags
CREATE POLICY "tx_tags_select_member" ON public.transaction_tags
    FOR SELECT USING (
        EXISTS (SELECT 1 FROM public.transactions t WHERE t.id = transaction_id AND public.is_ledger_member(t.ledger_id))
    );
CREATE POLICY "tx_tags_manage_editor" ON public.transaction_tags
    FOR ALL USING (
        EXISTS (SELECT 1 FROM public.transactions t WHERE t.id = transaction_id AND public.can_edit_ledger(t.ledger_id))
    ) WITH CHECK (
        EXISTS (SELECT 1 FROM public.transactions t WHERE t.id = transaction_id AND public.can_edit_ledger(t.ledger_id))
    );

-- Transaction Attachments
CREATE POLICY "attachments_select_member" ON public.transaction_attachments
    FOR SELECT USING (
        EXISTS (SELECT 1 FROM public.transactions t WHERE t.id = transaction_id AND public.is_ledger_member(t.ledger_id))
    );
CREATE POLICY "attachments_insert_own" ON public.transaction_attachments
    FOR INSERT WITH CHECK (
        auth.uid() = user_id AND
        EXISTS (SELECT 1 FROM public.transactions t WHERE t.id = transaction_id AND public.can_edit_ledger(t.ledger_id))
    );
CREATE POLICY "attachments_delete_own" ON public.transaction_attachments
    FOR DELETE USING (auth.uid() = user_id);

-- Budgets
CREATE POLICY "budgets_select_member" ON public.budgets
    FOR SELECT USING (public.is_ledger_member(ledger_id));
CREATE POLICY "budgets_insert_editor" ON public.budgets
    FOR INSERT WITH CHECK (auth.uid() = user_id AND public.can_edit_ledger(ledger_id));
CREATE POLICY "budgets_update_editor" ON public.budgets
    FOR UPDATE USING (public.can_edit_ledger(ledger_id)) WITH CHECK (public.can_edit_ledger(ledger_id));
CREATE POLICY "budgets_delete_editor" ON public.budgets
    FOR DELETE USING (public.can_edit_ledger(ledger_id));

-- Recurring Transactions
CREATE POLICY "recurring_select_member" ON public.recurring_transactions
    FOR SELECT USING (public.is_ledger_member(ledger_id));
CREATE POLICY "recurring_insert_editor" ON public.recurring_transactions
    FOR INSERT WITH CHECK (auth.uid() = user_id AND public.can_edit_ledger(ledger_id));
CREATE POLICY "recurring_update_editor" ON public.recurring_transactions
    FOR UPDATE USING (public.can_edit_ledger(ledger_id)) WITH CHECK (public.can_edit_ledger(ledger_id));
CREATE POLICY "recurring_delete_editor" ON public.recurring_transactions
    FOR DELETE USING (public.can_edit_ledger(ledger_id));
