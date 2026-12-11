-- Shared plan and booking state for Karunya Camp Travel Desk.
-- Visits are the source of truth for the tour plan.
create table if not exists public.visits (
  id uuid primary key default gen_random_uuid(),
  doctor text not null,
  visit_date date not null,
  city text not null check (city in ('thrissur', 'trivandrum')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references auth.users(id),
  constraint visits_unique unique (doctor, visit_date, city)
);

create index if not exists visits_visit_date_idx on public.visits (visit_date);

-- Ticket booking status / travel-date overrides keyed by deterministic leg_id.
create table if not exists public.ticket_statuses (
  leg_id text primary key,
  booked boolean not null default false,
  travel_date_override date,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);

create index if not exists ticket_statuses_booked_idx on public.ticket_statuses (booked);

-- Generic updated_at trigger.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists set_visits_updated_at on public.visits;
create trigger set_visits_updated_at
before update on public.visits
for each row execute function public.set_updated_at();

drop trigger if exists set_ticket_statuses_updated_at on public.ticket_statuses;
create trigger set_ticket_statuses_updated_at
before update on public.ticket_statuses
for each row execute function public.set_updated_at();

-- Row Level Security: internal staff app, authenticated users only.
alter table public.visits enable row level security;
alter table public.ticket_statuses enable row level security;

drop policy if exists "Authenticated users can read visits" on public.visits;
create policy "Authenticated users can read visits"
  on public.visits for select
  to authenticated
  using (true);

drop policy if exists "Authenticated users can insert visits" on public.visits;
create policy "Authenticated users can insert visits"
  on public.visits for insert
  to authenticated
  with check (true);

drop policy if exists "Authenticated users can update visits" on public.visits;
create policy "Authenticated users can update visits"
  on public.visits for update
  to authenticated
  using (true)
  with check (true);

drop policy if exists "Authenticated users can delete visits" on public.visits;
create policy "Authenticated users can delete visits"
  on public.visits for delete
  to authenticated
  using (true);

drop policy if exists "Authenticated users can read ticket statuses" on public.ticket_statuses;
create policy "Authenticated users can read ticket statuses"
  on public.ticket_statuses for select
  to authenticated
  using (true);

drop policy if exists "Authenticated users can insert ticket statuses" on public.ticket_statuses;
create policy "Authenticated users can insert ticket statuses"
  on public.ticket_statuses for insert
  to authenticated
  with check (true);

drop policy if exists "Authenticated users can update ticket statuses" on public.ticket_statuses;
create policy "Authenticated users can update ticket statuses"
  on public.ticket_statuses for update
  to authenticated
  using (true)
  with check (true);

drop policy if exists "Authenticated users can delete ticket statuses" on public.ticket_statuses;
create policy "Authenticated users can delete ticket statuses"
  on public.ticket_statuses for delete
  to authenticated
  using (true);

grant select, insert, update, delete on public.visits to authenticated;
grant select, insert, update, delete on public.ticket_statuses to authenticated;
