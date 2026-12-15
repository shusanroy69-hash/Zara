-- ============================================================
-- Zara attachments: private Storage policies
-- Run this ONCE in Supabase Dashboard -> SQL Editor -> New query.
--
-- Bucket:  zara-memory-files   (keep it PRIVATE)
-- Files are stored only under:  chat-attachments/<user-id>/...
-- A signed-in user can only upload, read and delete files inside
-- their OWN folder. Nobody can read another user's files.
-- Your existing zara_memories policies are not touched.
-- ============================================================

-- (Safe to run again: old versions of these policies are replaced.)
drop policy if exists "zara_att_insert_own" on storage.objects;
drop policy if exists "zara_att_select_own" on storage.objects;
drop policy if exists "zara_att_delete_own" on storage.objects;

create policy "zara_att_insert_own"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'zara-memory-files'
  and (storage.foldername(name))[1] = 'chat-attachments'
  and (storage.foldername(name))[2] = auth.uid()::text
);

create policy "zara_att_select_own"
on storage.objects for select to authenticated
using (
  bucket_id = 'zara-memory-files'
  and (storage.foldername(name))[1] = 'chat-attachments'
  and (storage.foldername(name))[2] = auth.uid()::text
);

create policy "zara_att_delete_own"
on storage.objects for delete to authenticated
using (
  bucket_id = 'zara-memory-files'
  and (storage.foldername(name))[1] = 'chat-attachments'
  and (storage.foldername(name))[2] = auth.uid()::text
);

-- Check: the bucket must still be private (public = false).
select id, public, file_size_limit from storage.buckets where id = 'zara-memory-files';
