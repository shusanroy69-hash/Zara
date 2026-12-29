-- Run once in Supabase > SQL Editor.
create table if not exists public.zara_push (
  token text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  updated_at timestamptz not null default now()
);
create index if not exists zara_push_user on public.zara_push(user_id);

create table if not exists public.zara_schedule (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null,
  send_at timestamptz not null,
  payload jsonb not null,
  status text not null default 'pending',
  error text,
  created_at timestamptz not null default now()
);
create index if not exists zara_schedule_due on public.zara_schedule(status, send_at);

-- Only the backend (service role) can read or write these tables.
alter table public.zara_push enable row level security;
alter table public.zara_schedule enable row level security;
