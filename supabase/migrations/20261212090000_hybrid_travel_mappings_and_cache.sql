-- Hybrid travel planning: verified Kerala stations, confirmed mappings and shared AI review cache.
-- Existing workspace_state remains the campaign source of truth; this migration is additive.

create table if not exists public.kerala_stations (
  code text primary key,
  name text not null
);

-- BEGIN GENERATED STATION ROWS
insert into public.kerala_stations (code, name) values
  ('AAM', 'Angadippuram'),
  ('AFK', 'Angamaly'),
  ('ALLP', 'Alappuzha'),
  ('AMLR', 'Amala Nagar'),
  ('AMPA', 'Ambalapuzha'),
  ('AMVA', 'Amaravila Halt'),
  ('AMY', 'Akathumuri'),
  ('AROR', 'Aroor Halt'),
  ('AVS', 'Auvaneeswaram'),
  ('AWY', 'Aluva'),
  ('BDJ', 'Vadakara'),
  ('BFR', 'Bekal Fort'),
  ('BPZA', 'Bharathapuzha H'),
  ('BRAM', 'Balaramapuram'),
  ('CAN', 'Kannur'),
  ('CDRA', 'Chandera'),
  ('CGV', 'Chingavanam'),
  ('CGY', 'Changanassery'),
  ('CHPD', 'Cheppad Halt'),
  ('CHV', 'Charvattur'),
  ('CKI', 'Chalakudy'),
  ('CLMD', 'Chullimada'),
  ('CLT', 'Kozhikode'),
  ('CMC', 'Chemancheri'),
  ('CNGR', 'Chengannur'),
  ('CQA', 'Cherukara'),
  ('CQL', 'Chirakkal'),
  ('CRY', 'Chirayinkil'),
  ('CS', 'Kannur South'),
  ('CTPE', 'Chandanattop Halt'),
  ('CWR', 'Chovvara'),
  ('CYN', 'Cheriyanad'),
  ('DAVM', 'Dhanuvachapuram'),
  ('DINR', 'Divine Nagar'),
  ('DMD', 'Dharmadam'),
  ('EKN', 'Ezhukone'),
  ('ELM', 'Elimala'),
  ('ERN', 'Ernakulam Town'),
  ('ERS', 'Ernakulam Junction'),
  ('ERSC', 'Ernakulam Jn. C'),
  ('ERSD', 'Ernakulam D Cabin'),
  ('ETK', 'Etakkot'),
  ('ETM', 'Ettumanur'),
  ('ETR', 'Elattur'),
  ('EVA', 'Edavai'),
  ('EZP', 'Ezhuppunna'),
  ('FK', 'Feroke'),
  ('GUV', 'Guruvayur'),
  ('HAD', 'Haripad'),
  ('IGL', 'Iringal'),
  ('IJK', 'Irinjalakuda'),
  ('IPL', 'Edappally'),
  ('IRP', 'Iravipuram'),
  ('KALD', 'Kalanad'),
  ('KAVR', 'Kalavur Halt'),
  ('KCVL', 'Kochuveli'),
  ('KDTY', 'Kaduturutti Halt'),
  ('KFE', 'Kurikad'),
  ('KFI', 'Kappil'),
  ('KFQ', 'Kumaranallur'),
  ('KFV', 'Kundara East'),
  ('KGQ', 'Kasaragod'),
  ('KJKD', 'Kanjikode'),
  ('KKZ', 'Kottarakkara'),
  ('KLAD', 'Kalanad Halt'),
  ('KLMR', 'Kalamassery'),
  ('KLQ', 'Kilikollur'),
  ('KMQ', 'Kumbla'),
  ('KN', 'Kadalundi'),
  ('KODN', 'Kodumunda'),
  ('KPQ', 'Kannapuram'),
  ('KPTM', 'Kanjiramittam'),
  ('KPY', 'Karunagappally'),
  ('KQK', 'Kotikulam'),
  ('KRAN', 'Koratti Angadi'),
  ('KRKD', 'Karakkad'),
  ('KRPP', 'Kuruppanthara'),
  ('KTKU', 'Kottekad'),
  ('KTU', 'Kuttippuram'),
  ('KTYM', 'Kottayam'),
  ('KUC', 'Karukkutty'),
  ('KUL', 'Kallayi'),
  ('KUMM', 'Kumbalam'),
  ('KUV', 'Kundara'),
  ('KVTA', 'Karuvatta Halt'),
  ('KVU', 'Kadakavur'),
  ('KXP', 'Kaniyapuram'),
  ('KYJ', 'Kayamkulam Junction'),
  ('KZC', 'Kulukkalur'),
  ('KZE', 'Kanhangad'),
  ('KZK', 'Kazhakuttam'),
  ('LDY', 'Lakkiti'),
  ('MAKM', 'Mararikulam'),
  ('MGK', 'Mulangunnathukavu'),
  ('MJS', 'Manjeshwar'),
  ('MLTR', 'Melattur'),
  ('MMDA', 'Muthalamada'),
  ('MNTT', 'Mulanturutti'),
  ('MNUR', 'Mannanur'),
  ('MNY', 'Mankarai'),
  ('MQO', 'Munroturuttu'),
  ('MQU', 'Murukkampuzha'),
  ('MUC', 'Mullurkara'),
  ('MUKE', 'Mukkali'),
  ('MVLK', 'Mavelikara'),
  ('MYY', 'Mayyanad'),
  ('NAU', 'Nadapuram Road'),
  ('NEM', 'Nemem'),
  ('NIL', 'Nilambur Road'),
  ('NLE', 'Nileshwar'),
  ('NYI', 'Nellayi'),
  ('NYY', 'Neyyattinkara'),
  ('OCR', 'Ochira'),
  ('OLR', 'Thrissur Ollur Halt'),
  ('OTP', 'Ottappalam'),
  ('PASA', 'Parassala'),
  ('PAY', 'Payyanur'),
  ('PAZ', 'Payangadi'),
  ('PDGM', 'Pudunagaram'),
  ('PEU', 'Perssannur'),
  ('PGI', 'Parappanangadi'),
  ('PGT', 'Palakkad Junction'),
  ('PGTN', 'Palakkad Town'),
  ('PGZ', 'Perunguzhi'),
  ('PKP', 'Pallikkara'),
  ('PKQ', 'Pattikkad'),
  ('PLL', 'Parli'),
  ('PLPM', 'Palappuram'),
  ('PNPR', 'Punnapra'),
  ('PNQ', 'Punkunnam'),
  ('PPNS', 'Pappinissery'),
  ('PRND', 'Perinad'),
  ('PTB', 'Pattambi'),
  ('PUK', 'Pudukad'),
  ('PUM', 'Pallippuram'),
  ('PUPR', 'Punnapra'),
  ('PVRD', 'Piravam Road'),
  ('PVU', 'Paravur'),
  ('PYOL', 'Payyoli'),
  ('QLD', 'Koyilandy'),
  ('QLN', 'Kollam Junction'),
  ('SRR', 'Shoranur Junction'),
  ('SRRB', 'Shoranur B Cabin'),
  ('SRTL', 'Cherthala'),
  ('STKT', 'Sasthankotta'),
  ('TA', 'Tanur'),
  ('TCR', 'Thrissur'),
  ('THZI', 'Takazhi'),
  ('TIR', 'Tirur'),
  ('TKQ', 'Trikarpur'),
  ('TKT', 'Tikkotti'),
  ('TLY', 'Thalassery'),
  ('TMPY', 'Tumboli'),
  ('TNU', 'Tirunettur'),
  ('TRTR', 'Triupunittura'),
  ('TRVL', 'Tiruvalla'),
  ('TRVZ', 'Tiruvizha'),
  ('TUA', 'Tirunavaya'),
  ('TUV', 'Tuvvur'),
  ('TUVR', 'Turavur'),
  ('TVC', 'Thiruvananthapuram Central'),
  ('TVP', 'Thiruvananthapuram Pettah'),
  ('TZH', 'Takazhi'),
  ('UAA', 'Uppala'),
  ('VAK', 'Varkala'),
  ('VAPM', 'Valapattanam'),
  ('VARD', 'Vaikam Road'),
  ('VAY', 'Vayalar'),
  ('VDK', 'Vadakannikapurm'),
  ('VDKS', 'Vadanam Kurussi Halt'),
  ('VEK', 'Vellarakkad'),
  ('VELI', 'Veli'),
  ('VLI', 'Vallikkunnu'),
  ('VLL', 'Vellayil'),
  ('VNB', 'Vaniyambalam'),
  ('VPZ', 'Vailapuzha'),
  ('VTK', 'Vallathol Nagar'),
  ('WH', 'West Hill'),
  ('WKI', 'Wadakkanchery')
on conflict (code) do update set name = excluded.name;
-- END GENERATED STATION ROWS

create table if not exists public.travel_doctors (
  id text primary key,
  name text not null,
  name_key text not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) default auth.uid()
);
create index if not exists travel_doctors_name_key_idx on public.travel_doctors(name_key);

create table if not exists public.travel_location_aliases (
  alias_key text primary key,
  alias text not null,
  location text not null,
  station_code text references public.kerala_stations(code),
  status text not null default 'unknown' check (status in ('verified','outside','unknown')),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) default auth.uid(),
  constraint travel_location_alias_station check ((status = 'verified' and station_code is not null) or (status <> 'verified' and station_code is null))
);

create table if not exists public.travel_doctor_aliases (
  alias_key text primary key,
  alias text not null,
  doctor_id text not null references public.travel_doctors(id) on delete cascade,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) default auth.uid()
);

create table if not exists public.travel_ai_reviews (
  fingerprint text primary key,
  result jsonb not null check (jsonb_typeof(result) = 'object'),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) default auth.uid()
);

-- Backfill known records and names already present in the shared workspace.
insert into public.travel_doctors (id, name, name_key) values
  ('doctor:suhail', 'Suhail', 'suhail'),
  ('doctor:tahsin', 'Tahsin', 'tahsin'),
  ('doctor:musafir', 'Musafir', 'musafir'),
  ('doctor:musthafa', 'Musthafa', 'musthafa')
on conflict (id) do nothing;

with raw as (
  select distinct coalesce(nullif(v->>'doctorId',''), null) as explicit_id,
         trim(regexp_replace(regexp_replace(coalesce(v->>'doctor',''), '^Dr[.]?[[:space:]]*', '', 'i'), '[''’]s$', '', 'i')) as name
  from public.workspace_state w, lateral jsonb_array_elements(case when jsonb_typeof(w.visits) = 'array' then w.visits else '[]'::jsonb end) v
  where coalesce(v->>'doctor','') <> ''
), normalized as (
  select explicit_id, name, regexp_replace(lower(name), '[^a-z0-9]+', '', 'g') as key,
         trim(both '-' from regexp_replace(lower(name), '[^a-z0-9]+', '-', 'g')) as slug
  from raw
)
insert into public.travel_doctors (id, name, name_key)
select coalesce(explicit_id, 'doctor:' || coalesce(nullif(slug,''), 'x' || left(md5(name),12))), name,
       coalesce(nullif(key,''), lower(name))
from normalized
where name <> ''
on conflict (id) do nothing;

-- Existing workspace policies authorize all authenticated staff. Match that policy
-- for shared mappings; no anonymous access and no service-role key in the client.
alter table public.kerala_stations enable row level security;
alter table public.travel_doctors enable row level security;
alter table public.travel_location_aliases enable row level security;
alter table public.travel_doctor_aliases enable row level security;
alter table public.travel_ai_reviews enable row level security;

drop policy if exists "Staff can read Kerala stations" on public.kerala_stations;
create policy "Staff can read Kerala stations" on public.kerala_stations for select to authenticated using (true);

drop policy if exists "Staff can read travel doctors" on public.travel_doctors;
create policy "Staff can read travel doctors" on public.travel_doctors for select to authenticated using (true);
drop policy if exists "Staff can insert travel doctors" on public.travel_doctors;
create policy "Staff can insert travel doctors" on public.travel_doctors for insert to authenticated with check (true);
drop policy if exists "Staff can update travel doctors" on public.travel_doctors;
create policy "Staff can update travel doctors" on public.travel_doctors for update to authenticated using (true) with check (true);
drop policy if exists "Staff can delete travel doctors" on public.travel_doctors;
create policy "Staff can delete travel doctors" on public.travel_doctors for delete to authenticated using (true);

drop policy if exists "Staff can read location aliases" on public.travel_location_aliases;
create policy "Staff can read location aliases" on public.travel_location_aliases for select to authenticated using (true);
drop policy if exists "Staff can insert location aliases" on public.travel_location_aliases;
create policy "Staff can insert location aliases" on public.travel_location_aliases for insert to authenticated with check (true);
drop policy if exists "Staff can update location aliases" on public.travel_location_aliases;
create policy "Staff can update location aliases" on public.travel_location_aliases for update to authenticated using (true) with check (true);
drop policy if exists "Staff can delete location aliases" on public.travel_location_aliases;
create policy "Staff can delete location aliases" on public.travel_location_aliases for delete to authenticated using (true);

drop policy if exists "Staff can read doctor aliases" on public.travel_doctor_aliases;
create policy "Staff can read doctor aliases" on public.travel_doctor_aliases for select to authenticated using (true);
drop policy if exists "Staff can insert doctor aliases" on public.travel_doctor_aliases;
create policy "Staff can insert doctor aliases" on public.travel_doctor_aliases for insert to authenticated with check (true);
drop policy if exists "Staff can update doctor aliases" on public.travel_doctor_aliases;
create policy "Staff can update doctor aliases" on public.travel_doctor_aliases for update to authenticated using (true) with check (true);
drop policy if exists "Staff can delete doctor aliases" on public.travel_doctor_aliases;
create policy "Staff can delete doctor aliases" on public.travel_doctor_aliases for delete to authenticated using (true);

drop policy if exists "Staff can read AI reviews" on public.travel_ai_reviews;
create policy "Staff can read AI reviews" on public.travel_ai_reviews for select to authenticated using (true);
drop policy if exists "Staff can insert AI reviews" on public.travel_ai_reviews;
create policy "Staff can insert AI reviews" on public.travel_ai_reviews for insert to authenticated with check (true);
drop policy if exists "Staff can update AI reviews" on public.travel_ai_reviews;
create policy "Staff can update AI reviews" on public.travel_ai_reviews for update to authenticated using (true) with check (true);

grant select on public.kerala_stations to authenticated;
grant select, insert, update, delete on public.travel_doctors, public.travel_location_aliases, public.travel_doctor_aliases to authenticated;
grant select, insert, update on public.travel_ai_reviews to authenticated;

drop trigger if exists set_travel_doctors_updated_at on public.travel_doctors;
create trigger set_travel_doctors_updated_at before update on public.travel_doctors for each row execute function public.set_updated_at();
drop trigger if exists set_travel_location_aliases_updated_at on public.travel_location_aliases;
create trigger set_travel_location_aliases_updated_at before update on public.travel_location_aliases for each row execute function public.set_updated_at();
drop trigger if exists set_travel_doctor_aliases_updated_at on public.travel_doctor_aliases;
create trigger set_travel_doctor_aliases_updated_at before update on public.travel_doctor_aliases for each row execute function public.set_updated_at();
drop trigger if exists set_travel_ai_reviews_updated_at on public.travel_ai_reviews;
create trigger set_travel_ai_reviews_updated_at before update on public.travel_ai_reviews for each row execute function public.set_updated_at();
