-- BeeTracker Private Storage Bucket & RLS Policies
-- Migration: 20261220000002_storage_policies.sql

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'beetracker-backups',
    'beetracker-backups',
    false,
    10485760, -- 10 MB per object
    ARRAY['application/json', 'application/octet-stream', 'image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE SET
    public = EXCLUDED.public,
    file_size_limit = EXCLUDED.file_size_limit;

CREATE POLICY "beetracker_storage_select_own"
ON storage.objects FOR SELECT
TO authenticated
USING (
    bucket_id = 'beetracker-backups'
    AND (storage.foldername(name))[1] = 'users'
    AND (storage.foldername(name))[2] = auth.uid()::text
);

CREATE POLICY "beetracker_storage_insert_own"
ON storage.objects FOR INSERT
TO authenticated
WITH CHECK (
    bucket_id = 'beetracker-backups'
    AND (storage.foldername(name))[1] = 'users'
    AND (storage.foldername(name))[2] = auth.uid()::text
);

CREATE POLICY "beetracker_storage_update_own"
ON storage.objects FOR UPDATE
TO authenticated
USING (
    bucket_id = 'beetracker-backups'
    AND (storage.foldername(name))[1] = 'users'
    AND (storage.foldername(name))[2] = auth.uid()::text
)
WITH CHECK (
    bucket_id = 'beetracker-backups'
    AND (storage.foldername(name))[1] = 'users'
    AND (storage.foldername(name))[2] = auth.uid()::text
);

CREATE POLICY "beetracker_storage_delete_own"
ON storage.objects FOR DELETE
TO authenticated
USING (
    bucket_id = 'beetracker-backups'
    AND (storage.foldername(name))[1] = 'users'
    AND (storage.foldername(name))[2] = auth.uid()::text
);
