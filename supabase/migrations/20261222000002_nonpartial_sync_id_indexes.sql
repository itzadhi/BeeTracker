-- Replace partial sync_id unique indexes with non-partial unique indexes
-- so PostgREST ON CONFLICT (user_id, sync_id) / (owner_id, sync_id) works.
-- NULL values remain distinct in PostgreSQL UNIQUE indexes.

DROP INDEX IF EXISTS public.idx_ledgers_owner_sync_id;
CREATE UNIQUE INDEX idx_ledgers_owner_sync_id
    ON public.ledgers (owner_id, sync_id);

DROP INDEX IF EXISTS public.idx_accounts_user_sync_id;
CREATE UNIQUE INDEX idx_accounts_user_sync_id
    ON public.accounts (user_id, sync_id);

DROP INDEX IF EXISTS public.idx_categories_user_sync_id;
CREATE UNIQUE INDEX idx_categories_user_sync_id
    ON public.categories (user_id, sync_id);

DROP INDEX IF EXISTS public.idx_transactions_user_sync_id;
CREATE UNIQUE INDEX idx_transactions_user_sync_id
    ON public.transactions (user_id, sync_id);
