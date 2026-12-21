-- Add theme_mode column to profiles so user theme preference syncs across devices
ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS theme_mode TEXT NOT NULL DEFAULT 'system'
    CHECK (theme_mode IN ('system', 'light', 'dark'));
