-- =====================================================================
-- FleetPulse cloud backend (Supabase / Postgres 15+)
--
-- What this does
--   * Gives the owner app a small cloud copy of drivers, vehicles and trips,
--     so the FleetPulse Driver app (iPhone) and the driver website (Android)
--     can see them.
--   * Lets drivers send updates back (trip start/finish, fuel, bills, inspections,
--     problems, odometer). The owner app pulls these in and deletes the photos.
--
-- How drivers sign in
--   The owner app asks for a one-time invite (valid 48 h). It is shown as a QR.
--   Scanning it swaps the invite for a device session (valid 90 days). Only
--   SHA-256 hashes of invites and sessions are stored. The owner can sign a
--   driver out of every device at once.
--
-- Security model
--   * Every table has Row Level Security. The publishable (anon) key alone can
--     read or write nothing directly.
--   * Drivers never touch tables. They call the driver_* functions below, which
--     check the session token and only allow the driver's own trips and vehicles.
--   * The owner signs in with Supabase Auth (email + password) and can only
--     reach rows of their own company.
--
-- How to run: Supabase dashboard → SQL Editor → New query → paste → Run.
-- Safe to run again after changes: tables are kept, functions are replaced.
-- =====================================================================

create schema if not exists fleet_private;
revoke all on schema fleet_private from public;

-- ---------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------

create table if not exists public.orgs (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null references auth.users (id) on delete cascade,
  name        text not null check (char_length(name) between 1 and 200),
  created_at  timestamptz not null default now()
);
create unique index if not exists orgs_owner_idx on public.orgs (owner_id);

create table if not exists public.drivers (
  id          uuid primary key,                       -- CrewMember.id in the owner app
  org_id      uuid not null references public.orgs (id) on delete cascade,
  name        text not null check (char_length(name) between 1 and 120),
  phone       text not null default '' check (char_length(phone) <= 30),
  updated_at  timestamptz not null default now()
);
create index if not exists drivers_org_idx on public.drivers (org_id);

create table if not exists public.vehicles (
  id           uuid primary key,                      -- Vehicle.id in the owner app
  org_id       uuid not null references public.orgs (id) on delete cascade,
  registration text not null check (char_length(registration) between 1 and 20),
  make_model   text not null default '' check (char_length(make_model) <= 120),
  vehicle_type text not null default '' check (char_length(vehicle_type) <= 40),
  fuel_type    text not null default '' check (char_length(fuel_type) <= 20),
  fuel_unit    text not null default 'L' check (char_length(fuel_unit) <= 5),
  odometer_km  numeric not null default 0 check (odometer_km >= 0),
  on_hold      boolean not null default false,
  hold_reason  text check (char_length(hold_reason) <= 300),
  updated_at   timestamptz not null default now()
);
create index if not exists vehicles_org_idx on public.vehicles (org_id);

create table if not exists public.trips (
  id              uuid primary key,                   -- Trip.id in the owner app
  org_id          uuid not null references public.orgs (id) on delete cascade,
  trip_code       text not null check (char_length(trip_code) <= 30),
  origin          text not null default '' check (char_length(origin) <= 200),
  destination     text not null default '' check (char_length(destination) <= 200),
  distance_km     numeric not null default 0,
  start_date      timestamptz,
  notes           text not null default '' check (char_length(notes) <= 2000),
  status          text not null default 'booked' check (status in ('booked', 'ongoing', 'completed')),
  vehicle_id      uuid references public.vehicles (id) on delete set null,
  driver_ids      uuid[] not null default '{}',
  helper_name     text check (char_length(helper_name) <= 120),
  started_at      timestamptz,
  completed_at    timestamptz,
  start_odometer  numeric,
  end_odometer    numeric,
  updated_at      timestamptz not null default now()
);
create index if not exists trips_org_idx on public.trips (org_id);
create index if not exists trips_drivers_idx on public.trips using gin (driver_ids);

create table if not exists public.driver_submissions (
  id           uuid primary key default gen_random_uuid(),
  org_id       uuid not null references public.orgs (id) on delete cascade,
  driver_id    uuid references public.drivers (id) on delete set null,
  driver_name  text not null default '',
  vehicle_id   uuid references public.vehicles (id) on delete set null,
  trip_id      uuid references public.trips (id) on delete set null,
  kind         text not null check (kind in
                 ('trip_start', 'trip_complete', 'fuel', 'expense', 'inspection', 'fault', 'odometer')),
  payload      jsonb not null default '{}',
  has_photo    boolean not null default false,
  created_at   timestamptz not null default now(),
  imported_at  timestamptz,
  import_note  text
);
create index if not exists submissions_pending_idx on public.driver_submissions (org_id, created_at)
  where imported_at is null;
create index if not exists submissions_driver_idx on public.driver_submissions (driver_id, created_at desc);

-- Receipt photos wait here until the owner app downloads them, then they are deleted.
create table if not exists public.submission_photos (
  submission_id uuid primary key references public.driver_submissions (id) on delete cascade,
  org_id        uuid not null references public.orgs (id) on delete cascade,
  data          bytea not null,
  created_at    timestamptz not null default now()
);

create table if not exists public.driver_invites (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs (id) on delete cascade,
  driver_id   uuid not null references public.drivers (id) on delete cascade,
  token_hash  text not null unique,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  used_at     timestamptz
);

create table if not exists public.driver_sessions (
  id            uuid primary key default gen_random_uuid(),
  org_id        uuid not null references public.orgs (id) on delete cascade,
  driver_id     uuid not null references public.drivers (id) on delete cascade,
  token_hash    text not null unique,
  device        text not null default '',
  created_at    timestamptz not null default now(),
  last_seen_at  timestamptz not null default now(),
  expires_at    timestamptz not null,
  revoked_at    timestamptz
);
create index if not exists sessions_driver_idx on public.driver_sessions (driver_id);

-- ---------------------------------------------------------------------
-- Row Level Security: the owner reaches only their own company.
-- ---------------------------------------------------------------------

create or replace function public.is_org_owner(p_org uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.orgs o where o.id = p_org and o.owner_id = (select auth.uid()));
$$;

alter table public.orgs               enable row level security;
alter table public.drivers            enable row level security;
alter table public.vehicles           enable row level security;
alter table public.trips              enable row level security;
alter table public.driver_submissions enable row level security;
alter table public.submission_photos  enable row level security;
alter table public.driver_invites     enable row level security;
alter table public.driver_sessions    enable row level security;

-- Nobody signed out may touch any table directly. Drivers use the functions further down.
revoke all on public.orgs, public.drivers, public.vehicles, public.trips, public.driver_submissions,
              public.submission_photos, public.driver_invites, public.driver_sessions from anon;

drop policy if exists "owner reads own org" on public.orgs;
create policy "owner reads own org" on public.orgs for select to authenticated
  using (owner_id = (select auth.uid()));
drop policy if exists "owner deletes own org" on public.orgs;
create policy "owner deletes own org" on public.orgs for delete to authenticated
  using (owner_id = (select auth.uid()));

drop policy if exists "owner manages drivers" on public.drivers;
create policy "owner manages drivers" on public.drivers for all to authenticated
  using (public.is_org_owner(org_id)) with check (public.is_org_owner(org_id));

drop policy if exists "owner manages vehicles" on public.vehicles;
create policy "owner manages vehicles" on public.vehicles for all to authenticated
  using (public.is_org_owner(org_id)) with check (public.is_org_owner(org_id));

drop policy if exists "owner manages trips" on public.trips;
create policy "owner manages trips" on public.trips for all to authenticated
  using (public.is_org_owner(org_id)) with check (public.is_org_owner(org_id));

drop policy if exists "owner reads submissions" on public.driver_submissions;
create policy "owner reads submissions" on public.driver_submissions for select to authenticated
  using (public.is_org_owner(org_id));
drop policy if exists "owner marks submissions" on public.driver_submissions;
create policy "owner marks submissions" on public.driver_submissions for update to authenticated
  using (public.is_org_owner(org_id)) with check (public.is_org_owner(org_id));
drop policy if exists "owner deletes submissions" on public.driver_submissions;
create policy "owner deletes submissions" on public.driver_submissions for delete to authenticated
  using (public.is_org_owner(org_id));

drop policy if exists "owner reads photos" on public.submission_photos;
create policy "owner reads photos" on public.submission_photos for select to authenticated
  using (public.is_org_owner(org_id));
drop policy if exists "owner deletes photos" on public.submission_photos;
create policy "owner deletes photos" on public.submission_photos for delete to authenticated
  using (public.is_org_owner(org_id));

drop policy if exists "owner reads invites" on public.driver_invites;
create policy "owner reads invites" on public.driver_invites for select to authenticated
  using (public.is_org_owner(org_id));

drop policy if exists "owner reads sessions" on public.driver_sessions;
create policy "owner reads sessions" on public.driver_sessions for select to authenticated
  using (public.is_org_owner(org_id));

-- A trip never moves backwards (booked → ongoing → completed). This keeps a driver's
-- "Start trip" from being undone when the owner app pushes its copy a moment later.
create or replace function fleet_private.trips_keep_progress()
returns trigger language plpgsql set search_path = '' as $$
begin
  if array_position(array['booked','ongoing','completed'], new.status)
     < array_position(array['booked','ongoing','completed'], old.status) then
    new.status := old.status;
  end if;
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trips_keep_progress on public.trips;
create trigger trips_keep_progress before update on public.trips
  for each row execute function fleet_private.trips_keep_progress();

-- ---------------------------------------------------------------------
-- Private helpers (not reachable through the API)
-- ---------------------------------------------------------------------

-- 64 hex characters from two random UUIDs: 244 random bits from the server's secure generator.
create or replace function fleet_private.new_token()
returns text language sql volatile set search_path = '' as $$
  select replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
$$;

create or replace function fleet_private.hash_token(p_token text)
returns text language sql immutable set search_path = '' as $$
  select encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex');
$$;

-- The session behind a token, or an error the apps recognise ("session_invalid").
create or replace function fleet_private.session_for(p_session text)
returns public.driver_sessions language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions;
begin
  select * into s from public.driver_sessions
   where token_hash = fleet_private.hash_token(p_session)
     and revoked_at is null and expires_at > now();
  if not found then
    raise exception 'session_invalid'
      using errcode = '28000', hint = 'Ask your fleet owner for a new sign-in QR.';
  end if;
  update public.driver_sessions set last_seen_at = now()
   where id = s.id and last_seen_at < now() - interval '1 minute';
  return s;
end $$;

-- A driver may use a vehicle only while it is on one of their open trips.
create or replace function fleet_private.vehicle_for(s public.driver_sessions, p_vehicle uuid)
returns public.vehicles language plpgsql security definer set search_path = '' as $$
declare
  v public.vehicles;
begin
  select * into v from public.vehicles
   where id = p_vehicle and org_id = s.org_id
     and exists (select 1 from public.trips t
                  where t.vehicle_id = p_vehicle and s.driver_id = any (t.driver_ids)
                    and t.status in ('booked', 'ongoing'))
   for update;
  if not found then
    raise exception 'This vehicle is not on any of your current trips.';
  end if;
  return v;
end $$;

create or replace function fleet_private.check_odometer(v public.vehicles, p_odometer numeric)
returns void language plpgsql set search_path = '' as $$
begin
  if p_odometer is null or p_odometer < 0 or p_odometer > 9999999 then
    raise exception 'Enter a valid odometer reading.';
  end if;
  if p_odometer < v.odometer_km then
    raise exception 'Odometer can''t be lower than the last reading (% km).', round(v.odometer_km);
  end if;
  if p_odometer > v.odometer_km + 20000 and v.odometer_km > 0 then
    raise exception 'That is over 20,000 km more than the last reading (% km). Check the number.', round(v.odometer_km);
  end if;
end $$;

create or replace function fleet_private.add_submission(
  s public.driver_sessions, p_kind text, p_vehicle uuid, p_trip uuid, p_payload jsonb, p_photo text
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id    uuid;
  v_bytes bytea;
  v_name  text;
begin
  if (select count(*) from public.driver_submissions
       where driver_id = s.driver_id and created_at > now() - interval '1 hour') >= 60 then
    raise exception 'Too many entries in the last hour. Please try again later.';
  end if;

  if p_photo is not null and length(p_photo) > 0 then
    if length(p_photo) > 2800000 then
      raise exception 'The photo is too large (about 2 MB at most).';
    end if;
    begin
      v_bytes := decode(p_photo, 'base64');
    exception when others then
      raise exception 'The photo could not be read.';
    end;
    -- Only JPEG or PNG, checked by their first bytes.
    if not (substring(v_bytes from 1 for 3) = '\xffd8ff'::bytea
            or substring(v_bytes from 1 for 8) = '\x89504e470d0a1a0a'::bytea) then
      raise exception 'The photo must be a JPEG or PNG image.';
    end if;
  end if;

  select name into v_name from public.drivers where id = s.driver_id;

  insert into public.driver_submissions (org_id, driver_id, driver_name, vehicle_id, trip_id, kind, payload, has_photo)
  values (s.org_id, s.driver_id, coalesce(v_name, ''), p_vehicle, p_trip, p_kind,
          coalesce(p_payload, '{}'), v_bytes is not null)
  returning id into v_id;

  if v_bytes is not null then
    insert into public.submission_photos (submission_id, org_id, data) values (v_id, s.org_id, v_bytes);
  end if;
  return v_id;
end $$;

create or replace function fleet_private.place_hold(p_vehicle uuid, p_reason text)
returns void language sql security definer set search_path = '' as $$
  update public.vehicles set on_hold = true, hold_reason = left(p_reason, 300) where id = p_vehicle;
$$;

-- ---------------------------------------------------------------------
-- Owner functions (signed-in owner only)
-- ---------------------------------------------------------------------

-- Returns the owner's cloud company, creating it the first time.
create or replace function public.owner_ensure_org(p_name text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_org uuid;
  v_name text := left(coalesce(nullif(trim(p_name), ''), 'My Fleet'), 200);
begin
  if v_uid is null then
    raise exception 'Sign in first.' using errcode = '28000';
  end if;
  select id into v_org from public.orgs where owner_id = v_uid;
  if v_org is null then
    insert into public.orgs (owner_id, name) values (v_uid, v_name) returning id into v_org;
  else
    update public.orgs set name = v_name where id = v_org and name <> v_name;
  end if;
  return v_org;
end $$;

-- A one-time sign-in code for a driver, valid 48 hours. Any older unused code for that
-- driver stops working. The plain code is returned once and never stored.
create or replace function public.owner_create_invite(p_driver uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_org     uuid;
  v_token   text := fleet_private.new_token();
  v_expires timestamptz := now() + interval '48 hours';
begin
  select d.org_id into v_org
    from public.drivers d join public.orgs o on o.id = d.org_id
   where d.id = p_driver and o.owner_id = auth.uid();
  if v_org is null then
    raise exception 'This driver is not in the cloud yet. Sync and try again.';
  end if;
  delete from public.driver_invites where driver_id = p_driver and used_at is null;
  insert into public.driver_invites (org_id, driver_id, token_hash, expires_at)
  values (v_org, p_driver, fleet_private.hash_token(v_token), v_expires);
  return jsonb_build_object('token', v_token, 'expires_at', v_expires);
end $$;

-- Signs a driver out everywhere and cancels any unused code. Returns how many devices were signed out.
create or replace function public.owner_revoke_driver(p_driver uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_count integer;
begin
  if not exists (select 1 from public.drivers d where d.id = p_driver and public.is_org_owner(d.org_id)) then
    raise exception 'Driver not found.';
  end if;
  update public.driver_sessions set revoked_at = now()
   where driver_id = p_driver and revoked_at is null;
  get diagnostics v_count = row_count;
  delete from public.driver_invites where driver_id = p_driver and used_at is null;
  return v_count;
end $$;

-- The receipt photo of a submission as base64 (runs with the owner's own permissions).
create or replace function public.owner_photo(p_submission uuid)
returns text language sql stable security invoker set search_path = '' as $$
  select translate(encode(data, 'base64'), E'\n', '') from public.submission_photos where submission_id = p_submission;
$$;

-- ---------------------------------------------------------------------
-- Driver functions (called with the publishable key and a session token)
-- ---------------------------------------------------------------------

-- Swaps a one-time QR code for a device session. The session token is returned once.
create or replace function public.driver_claim(p_invite text, p_device text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  inv     public.driver_invites;
  v_token text := fleet_private.new_token();
begin
  select * into inv from public.driver_invites
   where token_hash = fleet_private.hash_token(p_invite) for update;
  if not found or inv.used_at is not null or inv.expires_at <= now() then
    raise exception 'invite_invalid'
      using errcode = '28000',
            hint = 'This QR has expired or was already used. Ask your fleet owner for a new one.';
  end if;
  update public.driver_invites set used_at = now() where id = inv.id;
  insert into public.driver_sessions (org_id, driver_id, token_hash, device, expires_at)
  values (inv.org_id, inv.driver_id, fleet_private.hash_token(v_token),
          left(coalesce(p_device, ''), 80), now() + interval '90 days');
  return jsonb_build_object('session', v_token);
end $$;

-- Everything the driver screens need, in one call.
create or replace function public.driver_home(p_session text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions := fleet_private.session_for(p_session);
  v_driver   jsonb;
  v_trips    jsonb;
  v_vehicles jsonb;
  v_history  jsonb;
begin
  select jsonb_build_object('id', d.id, 'name', d.name, 'phone', d.phone, 'company', o.name)
    into v_driver
    from public.drivers d join public.orgs o on o.id = d.org_id
   where d.id = s.driver_id;

  select coalesce(jsonb_agg(x order by x.rank, x.sort_date), '[]') into v_trips
  from (
    select t.id, t.trip_code, t.origin, t.destination, t.distance_km, t.start_date, t.notes, t.status,
           t.vehicle_id, (select vv.registration from public.vehicles vv where vv.id = t.vehicle_id) as vehicle_registration,
           t.helper_name, t.started_at, t.completed_at, t.start_odometer, t.end_odometer,
           (select coalesce(jsonb_agg(d2.name), '[]') from public.drivers d2
             where d2.id = any (t.driver_ids) and d2.id <> s.driver_id) as co_drivers,
           case t.status when 'ongoing' then 0 when 'booked' then 1 else 2 end as rank,
           case t.status when 'completed' then -extract(epoch from coalesce(t.completed_at, t.start_date))
                         else extract(epoch from t.start_date) end as sort_date
      from public.trips t
     where t.org_id = s.org_id and s.driver_id = any (t.driver_ids)
       and (t.status <> 'completed' or coalesce(t.completed_at, t.start_date) > now() - interval '14 days')
  ) x;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', v.id, 'registration', v.registration, 'make_model', v.make_model,
           'vehicle_type', v.vehicle_type, 'fuel_type', v.fuel_type, 'fuel_unit', v.fuel_unit,
           'odometer_km', v.odometer_km, 'on_hold', v.on_hold, 'hold_reason', v.hold_reason)
           order by v.registration), '[]') into v_vehicles
    from public.vehicles v
   where v.org_id = s.org_id
     and v.id in (select t.vehicle_id from public.trips t
                   where s.driver_id = any (t.driver_ids) and t.status in ('booked', 'ongoing'));

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', h.id, 'kind', h.kind, 'payload', h.payload, 'created_at', h.created_at,
           'received', h.imported_at is not null, 'vehicle_id', h.vehicle_id, 'trip_id', h.trip_id,
           'has_photo', h.has_photo) order by h.created_at desc), '[]') into v_history
    from (select * from public.driver_submissions
           where driver_id = s.driver_id order by created_at desc limit 30) h;

  return jsonb_build_object('driver', v_driver, 'trips', v_trips, 'vehicles', v_vehicles,
                            'history', v_history, 'server_time', now());
end $$;

create or replace function public.driver_start_trip(p_session text, p_trip uuid, p_odometer numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions := fleet_private.session_for(p_session);
  t public.trips;
  v public.vehicles;
begin
  select * into t from public.trips
   where id = p_trip and org_id = s.org_id and s.driver_id = any (driver_ids) for update;
  if not found then raise exception 'Trip not found.'; end if;
  if t.status <> 'booked' then raise exception 'This trip has already been started.'; end if;
  if t.vehicle_id is null then raise exception 'No vehicle is assigned to this trip yet. Call your fleet owner.'; end if;

  select * into v from public.vehicles where id = t.vehicle_id for update;
  if v.on_hold then
    raise exception 'DO NOT DRIVE: % is on a safety hold (%). Call your fleet owner.',
      v.registration, coalesce(v.hold_reason, 'safety issue');
  end if;
  if exists (select 1 from public.trips o where o.vehicle_id = v.id and o.status = 'ongoing' and o.id <> t.id) then
    raise exception '% is already out on another trip.', v.registration;
  end if;
  perform fleet_private.check_odometer(v, p_odometer);

  update public.trips set status = 'ongoing', started_at = now(), start_odometer = p_odometer where id = t.id;
  update public.vehicles set odometer_km = greatest(odometer_km, p_odometer) where id = v.id;
  perform fleet_private.add_submission(s, 'trip_start', v.id, t.id, jsonb_build_object('odometer', p_odometer), null);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.driver_complete_trip(p_session text, p_trip uuid, p_odometer numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions := fleet_private.session_for(p_session);
  t public.trips;
  v public.vehicles;
begin
  select * into t from public.trips
   where id = p_trip and org_id = s.org_id and s.driver_id = any (driver_ids) for update;
  if not found then raise exception 'Trip not found.'; end if;
  if t.status <> 'ongoing' then raise exception 'Only a trip in progress can be completed.'; end if;

  select * into v from public.vehicles where id = t.vehicle_id for update;
  if found then
    perform fleet_private.check_odometer(v, p_odometer);
    if t.start_odometer is not null and p_odometer < t.start_odometer then
      raise exception 'Odometer can''t be lower than at the start of the trip (% km).', round(t.start_odometer);
    end if;
    update public.vehicles set odometer_km = greatest(odometer_km, p_odometer) where id = v.id;
  end if;

  update public.trips set status = 'completed', completed_at = now(), end_odometer = p_odometer where id = t.id;
  perform fleet_private.add_submission(s, 'trip_complete', t.vehicle_id, t.id,
                                       jsonb_build_object('odometer', p_odometer), null);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.driver_log_fuel(
  p_session text, p_vehicle uuid, p_trip uuid, p_odometer numeric, p_quantity numeric,
  p_amount numeric, p_full_tank boolean, p_photo text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions := fleet_private.session_for(p_session);
  v public.vehicles := fleet_private.vehicle_for(s, p_vehicle);
begin
  if p_quantity is null or p_quantity <= 0 or p_quantity > 2000 then
    raise exception 'Enter the fuel quantity.';
  end if;
  if p_amount is null or p_amount < 0 or p_amount > 1000000 then
    raise exception 'Enter a valid amount.';
  end if;
  if p_trip is not null and not exists (select 1 from public.trips
       where id = p_trip and org_id = s.org_id and s.driver_id = any (driver_ids)) then
    raise exception 'Trip not found.';
  end if;
  perform fleet_private.check_odometer(v, p_odometer);
  update public.vehicles set odometer_km = greatest(odometer_km, p_odometer) where id = v.id;
  perform fleet_private.add_submission(s, 'fuel', v.id, p_trip, jsonb_build_object(
    'odometer', p_odometer, 'quantity', p_quantity, 'amount', p_amount,
    'full_tank', coalesce(p_full_tank, true), 'unit', v.fuel_unit), p_photo);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.driver_log_expense(
  p_session text, p_trip uuid, p_category text, p_amount numeric, p_notes text, p_photo text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions := fleet_private.session_for(p_session);
  t public.trips;
  v_notes text := left(trim(coalesce(p_notes, '')), 500);
begin
  select * into t from public.trips
   where id = p_trip and org_id = s.org_id and s.driver_id = any (driver_ids)
     and (status <> 'completed' or completed_at > now() - interval '7 days');
  if not found then raise exception 'Pick one of your current trips (or one finished in the last 7 days).'; end if;
  if p_category not in ('fuel', 'toll', 'driverAllowance', 'loadingUnloading', 'enRouteRepair', 'other') then
    raise exception 'Choose a category.';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount > 1000000 then
    raise exception 'Enter an amount greater than 0.';
  end if;
  if p_category = 'other' and v_notes = '' then
    raise exception 'Add a note describing this expense.';
  end if;
  perform fleet_private.add_submission(s, 'expense', t.vehicle_id, t.id, jsonb_build_object(
    'category', p_category, 'amount', p_amount, 'notes', v_notes), p_photo);
  return jsonb_build_object('ok', true);
end $$;

-- p_items: [{"component":"brakes","result":"passed","note":""}, ...]
create or replace function public.driver_submit_inspection(
  p_session text, p_vehicle uuid, p_odometer numeric, p_items jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions := fleet_private.session_for(p_session);
  v public.vehicles := fleet_private.vehicle_for(s, p_vehicle);
  item     jsonb;
  v_clean  jsonb := '[]';
  v_hold   text;
begin
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Check at least one item.';
  end if;
  for item in select * from jsonb_array_elements(p_items) loop
    if item->>'component' not in ('brakes', 'steering', 'tyres', 'fluidLeakage', 'lights', 'mirrors', 'horn')
       or item->>'result' not in ('passed', 'minor', 'moderate', 'serious') then
      raise exception 'Unknown inspection item.';
    end if;
    v_clean := v_clean || jsonb_build_object('component', item->>'component', 'result', item->>'result',
                                             'note', left(coalesce(item->>'note', ''), 300));
    -- Same rule as the owner app: a serious brake, steering or tyre finding stops the vehicle.
    if item->>'result' = 'serious' and item->>'component' in ('brakes', 'steering', 'tyres') and v_hold is null then
      v_hold := initcap(item->>'component') || ': serious issue found in driver inspection';
    end if;
  end loop;
  if p_odometer is not null then
    perform fleet_private.check_odometer(v, p_odometer);
    update public.vehicles set odometer_km = greatest(odometer_km, p_odometer) where id = v.id;
  end if;
  if v_hold is not null then
    perform fleet_private.place_hold(v.id, v_hold);
  end if;
  perform fleet_private.add_submission(s, 'inspection', v.id, null,
    jsonb_build_object('odometer', p_odometer, 'items', v_clean), null);
  return jsonb_build_object('ok', true, 'hold', v_hold is not null);
end $$;

create or replace function public.driver_report_fault(
  p_session text, p_vehicle uuid, p_category text, p_severity text, p_description text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions := fleet_private.session_for(p_session);
  v public.vehicles := fleet_private.vehicle_for(s, p_vehicle);
  v_text text := left(trim(coalesce(p_description, '')), 500);
begin
  if p_category not in ('brakes', 'steering', 'tyres', 'engine', 'transmission', 'electrical',
                        'suspension', 'fluidLeak', 'lights', 'body', 'other') then
    raise exception 'Choose what the problem is with.';
  end if;
  if p_severity not in ('minor', 'moderate', 'critical') then
    raise exception 'Choose how serious it is.';
  end if;
  if v_text = '' then
    raise exception 'Describe the problem.';
  end if;
  if p_severity = 'critical' then
    perform fleet_private.place_hold(v.id, 'Driver reported: ' || v_text);
  end if;
  perform fleet_private.add_submission(s, 'fault', v.id, null, jsonb_build_object(
    'category', p_category, 'severity', p_severity, 'description', v_text), null);
  return jsonb_build_object('ok', true, 'hold', p_severity = 'critical');
end $$;

create or replace function public.driver_update_odometer(p_session text, p_vehicle uuid, p_odometer numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.driver_sessions := fleet_private.session_for(p_session);
  v public.vehicles := fleet_private.vehicle_for(s, p_vehicle);
begin
  perform fleet_private.check_odometer(v, p_odometer);
  update public.vehicles set odometer_km = greatest(odometer_km, p_odometer) where id = v.id;
  perform fleet_private.add_submission(s, 'odometer', v.id, null, jsonb_build_object('odometer', p_odometer), null);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.driver_sign_out(p_session text)
returns void language sql security definer set search_path = '' as $$
  update public.driver_sessions set revoked_at = now()
   where token_hash = fleet_private.hash_token(p_session) and revoked_at is null;
$$;

-- ---------------------------------------------------------------------
-- Who may call what
-- ---------------------------------------------------------------------

revoke execute on all functions in schema fleet_private from public;
revoke all on all tables in schema fleet_private from public;

revoke execute on function public.is_org_owner(uuid) from public, anon;
grant  execute on function public.is_org_owner(uuid) to authenticated;

revoke execute on function public.owner_ensure_org(text)        from public, anon;
revoke execute on function public.owner_create_invite(uuid)     from public, anon;
revoke execute on function public.owner_revoke_driver(uuid)     from public, anon;
revoke execute on function public.owner_photo(uuid)             from public, anon;
grant  execute on function public.owner_ensure_org(text)        to authenticated;
grant  execute on function public.owner_create_invite(uuid)     to authenticated;
grant  execute on function public.owner_revoke_driver(uuid)     to authenticated;
grant  execute on function public.owner_photo(uuid)             to authenticated;

grant execute on function public.driver_claim(text, text)                                              to anon, authenticated;
grant execute on function public.driver_home(text)                                                     to anon, authenticated;
grant execute on function public.driver_start_trip(text, uuid, numeric)                                to anon, authenticated;
grant execute on function public.driver_complete_trip(text, uuid, numeric)                             to anon, authenticated;
grant execute on function public.driver_log_fuel(text, uuid, uuid, numeric, numeric, numeric, boolean, text) to anon, authenticated;
grant execute on function public.driver_log_expense(text, uuid, text, numeric, text, text)             to anon, authenticated;
grant execute on function public.driver_submit_inspection(text, uuid, numeric, jsonb)                  to anon, authenticated;
grant execute on function public.driver_report_fault(text, uuid, text, text, text)                     to anon, authenticated;
grant execute on function public.driver_update_odometer(text, uuid, numeric)                           to anon, authenticated;
grant execute on function public.driver_sign_out(text)                                                 to anon, authenticated;

-- Ask the API to reload its schema cache so the new functions are visible straight away.
notify pgrst, 'reload schema';
