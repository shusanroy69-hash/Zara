-- ============================================================
-- Zara Gmail connector: table for the (encrypted) Gmail login.
-- Run this ONCE in Supabase Dashboard -> SQL Editor -> New query.
--
-- Row Level Security is ON and there are NO policies, so the app
-- and other users can never read this table. Only the Zara backend
-- (service role key, kept in Cloudflare secrets) can use it.
-- The refresh token inside is additionally AES-encrypted by the backend.
-- ============================================================

create table if not exists public.zara_gmail (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  email         text,
  refresh_token text not null,
  updated_at    timestamptz not null default now()
);

alter table public.zara_gmail enable row level security;

revoke all on public.zara_gmail from anon, authenticated;
