-- Composite indexes for common BeeTracker queries (ledger timeline, sync delta, active accounts/budgets)
CREATE INDEX IF NOT EXISTS idx_transactions_ledger_occurred
    ON public.transactions (ledger_id, occurred_at DESC)
    WHERE is_deleted = FALSE;

CREATE INDEX IF NOT EXISTS idx_transactions_user_sync
    ON public.transactions (user_id, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_accounts_ledger_active
    ON public.accounts (ledger_id)
    WHERE is_deleted = FALSE;

CREATE INDEX IF NOT EXISTS idx_budgets_ledger_active
    ON public.budgets (ledger_id)
    WHERE is_deleted = FALSE;
