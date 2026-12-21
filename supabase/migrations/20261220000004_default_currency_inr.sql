-- Set default currency to INR (Indian Rupee) across BeeTracker tables
ALTER TABLE public.profiles ALTER COLUMN default_currency SET DEFAULT 'INR';
ALTER TABLE public.ledgers ALTER COLUMN currency SET DEFAULT 'INR';
ALTER TABLE public.accounts ALTER COLUMN currency SET DEFAULT 'INR';
ALTER TABLE public.transactions ALTER COLUMN currency SET DEFAULT 'INR';
