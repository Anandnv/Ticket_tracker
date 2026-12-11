-- Single-row shared workspace state for the app.
-- This keeps sync simple and matches the app's local state model.
create table if not exists public.workspace_state (
  id text primary key default 'default',
  visits jsonb not null default '[]'::jsonb,
  booked jsonb not null default '{}'::jsonb,
  date_overrides jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id),
  constraint workspace_state_singleton check (id = 'default')
);

drop trigger if exists set_workspace_state_updated_at on public.workspace_state;
create trigger set_workspace_state_updated_at
before update on public.workspace_state
for each row execute function public.set_updated_at();

alter table public.workspace_state enable row level security;

drop policy if exists "Authenticated users can read workspace state" on public.workspace_state;
create policy "Authenticated users can read workspace state"
  on public.workspace_state for select
  to authenticated
  using (true);

drop policy if exists "Authenticated users can insert workspace state" on public.workspace_state;
create policy "Authenticated users can insert workspace state"
  on public.workspace_state for insert
  to authenticated
  with check (true);

drop policy if exists "Authenticated users can update workspace state" on public.workspace_state;
create policy "Authenticated users can update workspace state"
  on public.workspace_state for update
  to authenticated
  using (true)
  with check (true);

grant select, insert, update on public.workspace_state to authenticated;

-- Seed the default row (no-op if it exists).
insert into public.workspace_state (id)
values ('default')
on conflict (id) do nothing;
