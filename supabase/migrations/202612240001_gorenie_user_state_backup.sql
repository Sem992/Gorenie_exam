-- Durable per-account snapshot for all GORENIE EXAM learning progress.
create table if not exists public.gorenie_user_state (
  user_id uuid primary key references auth.users(id) on delete cascade,
  state jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.gorenie_user_state enable row level security;
revoke all on public.gorenie_user_state from anon, authenticated;
grant select, insert, update on public.gorenie_user_state to authenticated;
drop policy if exists gorenie_user_state_select_own on public.gorenie_user_state;
create policy gorenie_user_state_select_own on public.gorenie_user_state
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists gorenie_user_state_insert_own on public.gorenie_user_state;
create policy gorenie_user_state_insert_own on public.gorenie_user_state
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists gorenie_user_state_update_own on public.gorenie_user_state;
create policy gorenie_user_state_update_own on public.gorenie_user_state
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
