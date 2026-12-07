-- WASRA platform – 001: foundation
--
-- Builds the "platform" schema inside the WASRA Supabase: organisers, venues,
-- settings, the member register, logins and roles, with row-level security.
--
-- Touches nothing in "public" (WASRA One keeps running unchanged).
-- Safe to run more than once.
--
-- After running: Supabase dashboard -> Settings -> API -> Exposed schemas -> add "platform".

begin;

create schema if not exists platform;

revoke all on schema platform from public;
grant usage on schema platform to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Shared helpers
-- ---------------------------------------------------------------------------
create or replace function platform.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    new.updated_at := now();
    return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Organisers, venues, features and settings
-- ---------------------------------------------------------------------------
create table if not exists platform.organisers (
    id bigint generated always as identity primary key,
    code text not null unique check (code ~ '^[A-Z0-9_]{2,12}$'),
    name text not null,
    short_name text,
    kind text not null check (kind in ('association', 'club')),
    clubt_id bigint unique,                     -- public."ClubT"."CLUBID"
    logo_path text,
    colour_primary text,
    colour_secondary text,
    report_footer text,
    payment_provider text not null default 'none' check (payment_provider in ('none', 'square', 'stripe')),
    payment_account_ref text,                   -- an account or location id, never a secret key
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists platform.venues (
    id bigint generated always as identity primary key,
    code text not null unique check (code ~ '^[A-Z0-9_]{2,16}$'),
    name text not null,
    address text,
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists platform.organiser_venues (
    organiser_id bigint not null references platform.organisers (id) on delete cascade,
    venue_id bigint not null references platform.venues (id) on delete cascade,
    is_home boolean not null default false,
    primary key (organiser_id, venue_id)
);

create table if not exists platform.venue_bays (
    id bigint generated always as identity primary key,
    venue_id bigint not null references platform.venues (id) on delete cascade,
    bay_number smallint not null check (bay_number between 1 and 200),
    label text,
    is_accessible boolean not null default false,  -- e.g. wheelchair access
    is_active boolean not null default true,
    notes text,
    unique (venue_id, bay_number)
);

-- Which parts of the platform an organiser uses.
create table if not exists platform.organiser_features (
    organiser_id bigint primary key references platform.organisers (id) on delete cascade,
    allocation boolean not null default false,
    meyton boolean not null default false,
    online_entry boolean not null default false,
    payments boolean not null default false,
    championship boolean not null default false,
    visitors boolean not null default false,
    wapol_form boolean not null default false,
    updated_at timestamptz not null default now()
);

-- Rules that used to be hard-coded (bays, details, visitor bays, start list codes ...).
create table if not exists platform.organiser_settings (
    organiser_id bigint primary key references platform.organisers (id) on delete cascade,
    settings jsonb not null default '{}'::jsonb check (jsonb_typeof(settings) = 'object'),
    updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- The member register
-- ---------------------------------------------------------------------------
create table if not exists platform.people (
    id bigint generated always as identity primary key,
    wasra_number integer not null unique check (wasra_number > 0),
    first_name text,
    middle_name text,
    surname text not null check (btrim(surname) <> ''),
    preferred_name text,
    sex text,
    is_active boolean not null default true,
    source text not null default 'manual' check (source in ('membert', 'wasps', 'manual')),
    wasps_member_id bigint unique,              -- WASPS public.members.id
    notes text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists people_name_idx on platform.people (lower(surname), lower(first_name));

-- Admin-only personal details, kept apart so ordinary staff never see them.
create table if not exists platform.people_private (
    person_id bigint primary key references platform.people (id) on delete cascade,
    date_of_birth date,
    email text,
    phone text,
    firearms_authority text,
    firearms_authority_status text not null default 'unknown'
        check (firearms_authority_status in ('recorded', 'collect', 'not_required', 'unknown')),
    updated_at timestamptz not null default now()
);

-- Association financial years (replaces the hard-coded FKFYID = 3).
create table if not exists platform.financial_years (
    id bigint primary key,                      -- same number as public."PaidT"."FKFYID"
    label text not null unique,                 -- e.g. '2026/2027'
    starts_on date,
    ends_on date,
    is_current boolean not null default false,
    check (ends_on is null or starts_on is null or ends_on > starts_on)
);

create unique index if not exists financial_years_one_current
    on platform.financial_years (is_current) where is_current;

-- Paid WASRA membership per person per year (from PaidT).
create table if not exists platform.association_memberships (
    id bigint generated always as identity primary key,
    person_id bigint not null references platform.people (id) on delete cascade,
    financial_year_id bigint not null references platform.financial_years (id),
    member_type text,                           -- PaidT.Mtype
    member_type_code text,                      -- PaidT.FKMemTypID
    paid boolean not null default true,
    paid_on date,                               -- PaidT.EntryDate
    nif_signed boolean,
    tra_terms_accepted boolean,
    wasra_terms_accepted boolean,
    card_printed boolean,
    committee_approval text,
    notes text,
    source_paid_id bigint unique,               -- PaidT.ID, so a re-run updates the same row
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (person_id, financial_year_id)
);

-- Club memberships: a person can belong to several clubs, one is home.
create table if not exists platform.club_memberships (
    id bigint generated always as identity primary key,
    person_id bigint not null references platform.people (id) on delete cascade,
    organiser_id bigint not null references platform.organisers (id) on delete cascade,
    is_home boolean not null default false,
    membership_type text,
    shooting_class text,
    joined_on date,
    left_on date,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (person_id, organiser_id)
);

create unique index if not exists club_memberships_one_home
    on platform.club_memberships (person_id) where is_home;

-- A club's own membership year (WASPS membership_periods).
create table if not exists platform.club_membership_periods (
    id bigint generated always as identity primary key,
    person_id bigint not null references platform.people (id) on delete cascade,
    organiser_id bigint not null references platform.organisers (id) on delete cascade,
    membership_year text not null,
    membership_type text,
    membership_category text,
    renewal_status text not null default 'unknown'
        check (renewal_status in ('current', 'renewal_required', 'new_member', 'not_member', 'unknown')),
    championship_eligible boolean not null default false,
    may_shoot boolean not null default true,
    fee_paid boolean not null default false,
    fee_paid_date date,
    entry_date date,
    notes text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (person_id, organiser_id, membership_year)
);

-- Card / QR values used at sign-in.
create table if not exists platform.credentials (
    id bigint generated always as identity primary key,
    person_id bigint not null references platform.people (id) on delete cascade,
    credential_type text not null default 'wasra_card' check (credential_type in ('wasra_card', 'qr', 'barcode', 'manual')),
    credential_value text not null unique,
    is_active boolean not null default true,
    created_at timestamptz not null default now()
);

-- Medical bay locks (replaces FIXED_BAYS). Reason is admin-only.
create table if not exists platform.bay_locks (
    id bigint generated always as identity primary key,
    person_id bigint not null references platform.people (id) on delete cascade,
    bay_number smallint not null check (bay_number between 1 and 200),
    organiser_id bigint references platform.organisers (id) on delete cascade,  -- null = all organisers
    venue_id bigint references platform.venues (id) on delete cascade,          -- null = all venues
    reason text,
    is_active boolean not null default true,
    created_by uuid default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Logins and roles
-- ---------------------------------------------------------------------------
-- A role can be set up by email before the person has a login; it attaches
-- to their login (user_id) the first time they sign in with that email.
create table if not exists platform.staff_roles (
    id bigint generated always as identity primary key,
    organiser_id bigint not null references platform.organisers (id) on delete cascade,
    email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    user_id uuid references auth.users (id) on delete set null,
    display_name text,
    role text not null check (role in ('admin', 'organiser', 'sign_in', 'read_only')),
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create unique index if not exists staff_roles_one_per_organiser
    on platform.staff_roles (organiser_id, lower(email));

-- Keys, lockers, venue issues and notices access (replaces register_access and portal_user_scope).
create table if not exists platform.register_permissions (
    id bigint generated always as identity primary key,
    email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    user_id uuid references auth.users (id) on delete set null,
    register text not null check (register in ('keys', 'lockers', 'issues', 'notices')),
    access_level text not null check (access_level in ('report', 'view', 'edit')),
    organiser_id bigint references platform.organisers (id) on delete cascade,
    venue_id bigint references platform.venues (id) on delete cascade,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (access_level <> 'report' or register = 'issues'),
    check (organiser_id is not null or venue_id is not null)
);

create unique index if not exists register_permissions_unique
    on platform.register_permissions (lower(email), register, coalesce(organiser_id, 0), coalesce(venue_id, 0));

-- A member's login, linked to their register entry. One login per person.
create table if not exists platform.member_accounts (
    user_id uuid primary key references auth.users (id) on delete cascade,
    person_id bigint not null unique references platform.people (id) on delete cascade,
    linked_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- updated_at triggers
-- ---------------------------------------------------------------------------
do $do$
declare
    t text;
begin
    foreach t in array array[
        'organisers', 'venues', 'organiser_features', 'organiser_settings', 'people',
        'people_private', 'association_memberships', 'club_memberships',
        'club_membership_periods', 'bay_locks', 'staff_roles', 'register_permissions'
    ]
    loop
        execute format('drop trigger if exists %I on platform.%I', t || '_touch', t);
        execute format(
            'create trigger %I before update on platform.%I for each row execute function platform.touch_updated_at()',
            t || '_touch', t
        );
    end loop;
end
$do$;

-- ---------------------------------------------------------------------------
-- Who is signed in, and what may they do?
-- ---------------------------------------------------------------------------
-- Signed-in email from the login token (lower case), or null. Used only to show a person their own rows.
create or replace function platform.my_email()
returns text
language sql
stable
set search_path = ''
as $$
    select nullif(lower(coalesce(auth.jwt() ->> 'email', '')), '')
$$;

-- Active roles of the signed-in person: matched on login, or on email until the login is attached.
create or replace function platform.my_roles()
returns table (organiser_id bigint, role text)
language sql
stable
security definer
set search_path = ''
as $$
    select sr.organiser_id, sr.role
    from platform.staff_roles sr
    join platform.organisers o on o.id = sr.organiser_id and o.is_active
    where sr.is_active
      and auth.uid() is not null
      and (sr.user_id = auth.uid()
           or (sr.user_id is null and exists (
                   -- Matching by email only counts once the login's email is confirmed.
                   select 1 from auth.users u
                   where u.id = auth.uid()
                     and u.email_confirmed_at is not null
                     and lower(u.email) = lower(sr.email))))
$$;

create or replace function platform.has_role(p_organiser_id bigint, p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from platform.my_roles() r
        where r.organiser_id = p_organiser_id and r.role = any (p_roles)
    )
$$;

-- Admin of the association (WASRA). They look after the shared register.
create or replace function platform.is_association_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from platform.my_roles() r
        join platform.organisers o on o.id = r.organiser_id
        where o.kind = 'association' and r.role = 'admin'
    )
$$;

-- Any active staff role anywhere (sign-in desks need to look members up).
create or replace function platform.is_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from platform.my_roles())
$$;

-- Admin anywhere.
create or replace function platform.is_any_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from platform.my_roles() r where r.role = 'admin')
$$;

-- The register entry linked to the signed-in member, or null.
create or replace function platform.my_person_id()
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
    select ma.person_id from platform.member_accounts ma where ma.user_id = auth.uid()
$$;

-- Called by the app after sign-in: attaches roles set up by email to this login.
create or replace function platform.claim_my_roles()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_email text := platform.my_email();
    v_confirmed timestamptz;
    v_roles integer;
    v_registers integer;
begin
    if auth.uid() is null or v_email is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;

    select email_confirmed_at into v_confirmed from auth.users where id = auth.uid();
    if v_confirmed is null then
        return jsonb_build_object('outcome', 'email_not_confirmed');
    end if;

    update platform.staff_roles set user_id = auth.uid()
    where user_id is null and lower(email) = v_email;
    get diagnostics v_roles = row_count;

    update platform.register_permissions set user_id = auth.uid()
    where user_id is null and lower(email) = v_email;
    get diagnostics v_registers = row_count;

    return jsonb_build_object('outcome', 'ok', 'roles_attached', v_roles, 'registers_attached', v_registers);
end;
$$;

-- Shown to the app after sign-in: what this login can do.
create or replace function platform.my_access()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'signed_in', auth.uid() is not null,
        'association_admin', platform.is_association_admin(),
        'person_id', platform.my_person_id(),
        'roles', coalesce((
            select jsonb_agg(jsonb_build_object('organiser_id', o.id, 'code', o.code, 'name', o.name, 'role', r.role)
                             order by o.kind, o.name)
            from platform.my_roles() r join platform.organisers o on o.id = r.organiser_id
        ), '[]'::jsonb)
    )
$$;

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------
do $do$
declare
    t text;
begin
    foreach t in array array[
        'organisers', 'venues', 'organiser_venues', 'venue_bays', 'organiser_features',
        'organiser_settings', 'people', 'people_private', 'financial_years',
        'association_memberships', 'club_memberships', 'club_membership_periods',
        'credentials', 'bay_locks', 'staff_roles', 'register_permissions', 'member_accounts'
    ]
    loop
        execute format('alter table platform.%I enable row level security', t);
    end loop;
end
$do$;

-- Small helper so each policy is one line.
create or replace function pg_temp.policy(p_table text, p_name text, p_cmd text, p_using text, p_check text default null)
returns void
language plpgsql
as $$
begin
    execute format('drop policy if exists %I on platform.%I', p_name, p_table);
    execute format(
        'create policy %I on platform.%I for %s to authenticated %s %s',
        p_name, p_table, p_cmd,
        case when p_cmd = 'insert' then '' else 'using (' || p_using || ')' end,
        case when p_cmd in ('insert', 'update', 'all') then 'with check (' || coalesce(p_check, p_using) || ')' else '' end
    );
end;
$$;

-- Organisers, venues, bays, features: any signed-in person may read; admins change their own.
select pg_temp.policy('organisers', 'organisers_read', 'select', 'true');
select pg_temp.policy('organisers', 'organisers_write', 'all',
    'platform.is_association_admin() or platform.has_role(id, array[''admin''])');

select pg_temp.policy('venues', 'venues_read', 'select', 'true');
select pg_temp.policy('venues', 'venues_write', 'all', 'platform.is_association_admin()');

select pg_temp.policy('organiser_venues', 'organiser_venues_read', 'select', 'true');
select pg_temp.policy('organiser_venues', 'organiser_venues_write', 'all', 'platform.is_association_admin()');

select pg_temp.policy('venue_bays', 'venue_bays_read', 'select', 'true');
select pg_temp.policy('venue_bays', 'venue_bays_write', 'all',
    'platform.is_association_admin() or exists (select 1 from platform.organiser_venues ov
       where ov.venue_id = venue_bays.venue_id and platform.has_role(ov.organiser_id, array[''admin'']))');

select pg_temp.policy('organiser_features', 'organiser_features_read', 'select', 'true');
select pg_temp.policy('organiser_features', 'organiser_features_write', 'all',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin''])');

select pg_temp.policy('organiser_settings', 'organiser_settings_read', 'select',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('organiser_settings', 'organiser_settings_write', 'all',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin''])');

-- The register: staff look members up; members see themselves; WASRA admins maintain it.
select pg_temp.policy('people', 'people_read', 'select',
    'platform.is_staff() or id = platform.my_person_id()');
select pg_temp.policy('people', 'people_write', 'all', 'platform.is_association_admin()');

-- Private details: WASRA admins, or an admin of a club the person belongs to.
select pg_temp.policy('people_private', 'people_private_admin', 'all',
    'platform.is_association_admin() or exists (select 1 from platform.club_memberships cm
       where cm.person_id = people_private.person_id and platform.has_role(cm.organiser_id, array[''admin'']))');

select pg_temp.policy('financial_years', 'financial_years_read', 'select', 'true');
select pg_temp.policy('financial_years', 'financial_years_write', 'all', 'platform.is_association_admin()');

select pg_temp.policy('association_memberships', 'association_memberships_read', 'select',
    'platform.is_staff() or person_id = platform.my_person_id()');
select pg_temp.policy('association_memberships', 'association_memberships_write', 'all',
    'platform.is_association_admin()');

select pg_temp.policy('club_memberships', 'club_memberships_read', 'select',
    'platform.is_staff() or person_id = platform.my_person_id()');
select pg_temp.policy('club_memberships', 'club_memberships_write', 'all',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin'', ''organiser''])');

select pg_temp.policy('club_membership_periods', 'club_membership_periods_read', 'select',
    'platform.is_association_admin() or person_id = platform.my_person_id()
     or platform.has_role(organiser_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('club_membership_periods', 'club_membership_periods_write', 'all',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin'', ''organiser''])');

select pg_temp.policy('credentials', 'credentials_read', 'select', 'platform.is_staff()');
select pg_temp.policy('credentials', 'credentials_write', 'all', 'platform.is_association_admin()');

-- Bay locks: admins only (the reason is medical).
select pg_temp.policy('bay_locks', 'bay_locks_read', 'select', 'platform.is_any_admin()');
select pg_temp.policy('bay_locks', 'bay_locks_write', 'all',
    'platform.is_association_admin()
     or (organiser_id is not null and platform.has_role(organiser_id, array[''admin'']))');

-- Roles: see your own; admins manage their organiser; WASRA admins manage all.
select pg_temp.policy('staff_roles', 'staff_roles_read', 'select',
    'user_id = auth.uid() or lower(email) = platform.my_email()
     or platform.is_association_admin() or platform.has_role(organiser_id, array[''admin''])');
select pg_temp.policy('staff_roles', 'staff_roles_write', 'all',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin''])');

select pg_temp.policy('register_permissions', 'register_permissions_read', 'select',
    'user_id = auth.uid() or lower(email) = platform.my_email() or platform.is_association_admin()
     or (organiser_id is not null and platform.has_role(organiser_id, array[''admin'']))');
select pg_temp.policy('register_permissions', 'register_permissions_write', 'all',
    'platform.is_association_admin()
     or (organiser_id is not null and platform.has_role(organiser_id, array[''admin'']))');

-- Member logins are linked through a checked function (later migration), never written directly.
select pg_temp.policy('member_accounts', 'member_accounts_read', 'select',
    'user_id = auth.uid() or platform.is_association_admin()');

-- ---------------------------------------------------------------------------
-- Grants (row-level security above decides which rows)
-- ---------------------------------------------------------------------------
grant select, insert, update, delete on all tables in schema platform to authenticated;
revoke insert, update, delete on platform.member_accounts from authenticated;
grant all on all tables in schema platform to service_role;
revoke all on all tables in schema platform from anon;

revoke all on all functions in schema platform from public, anon;
grant execute on function
    platform.my_email(), platform.my_roles(), platform.has_role(bigint, text[]),
    platform.is_association_admin(), platform.is_staff(), platform.is_any_admin(),
    platform.my_person_id(), platform.claim_my_roles(), platform.my_access()
    to authenticated;

-- ---------------------------------------------------------------------------
-- Starting data
-- ---------------------------------------------------------------------------
insert into platform.organisers (code, name, short_name, kind) values
    ('WASRA', 'West Australian Smallbore Rifle Association', 'WASRA', 'association'),
    ('WASPS', 'WA Smallbore Precision Shooters', 'WASPS', 'club'),
    ('KALA',  'Kalamunda Smallbore Rifle Club', 'Kala RBA', 'club'),
    ('SUBI',  'Subiaco', 'Subiaco', 'club'),
    ('DONNY', 'Donnybrook', 'Donnybrook', 'club')
on conflict (code) do nothing;

insert into platform.venues (code, name) values
    ('WHITEMAN', 'Whiteman Park'),
    ('DONNYBROOK', 'Donnybrook range')
on conflict (code) do nothing;

insert into platform.organiser_venues (organiser_id, venue_id, is_home)
select o.id, v.id, true
from (values ('WASRA', 'WHITEMAN'), ('WASPS', 'WHITEMAN'), ('KALA', 'WHITEMAN'),
             ('SUBI', 'WHITEMAN'), ('DONNY', 'DONNYBROOK')) x (org, ven)
join platform.organisers o on o.code = x.org
join platform.venues v on v.code = x.ven
on conflict do nothing;

-- Whiteman Park: physical bays 1–32 (from the WASPS allocation rules).
insert into platform.venue_bays (venue_id, bay_number)
select v.id, b from platform.venues v, generate_series(1, 32) b
where v.code = 'WHITEMAN'
on conflict do nothing;

insert into platform.organiser_features (organiser_id)
select id from platform.organisers
on conflict do nothing;

update platform.organiser_features f
set allocation = true, meyton = true, online_entry = true, payments = true,
    championship = true, visitors = true, wapol_form = true
from platform.organisers o
where o.id = f.organiser_id and o.code = 'WASPS'
  and not (f.allocation or f.meyton or f.online_entry);

insert into platform.organiser_settings (organiser_id) select id from platform.organisers
on conflict do nothing;

-- WASPS rules, moved out of lib/event-allocation/rules.ts. Only set the first time.
update platform.organiser_settings s
set settings = jsonb_build_object(
        'detail_count', 4,
        'bays', jsonb_build_object('from', 1, 'to', 32),
        'electronic_bays', jsonb_build_array(2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,21,22,23,24,25,26,27,28,29,30),
        'visitor_bays', jsonb_build_array(17, 18, 19, 20),
        'paper_preferred_bays', jsonb_build_array(1, 32),
        'ninety_start_bay', 32,
        'bay_mode', 'fixed_per_event',
        'volunteer_roles', jsonb_build_array('Range Officer', 'Trainee Range Officer', 'Visitor Assistant'),
        'start_list', jsonb_build_object(
            'club_name', 'WA Smallbore Precision Shooters',
            'match_code_detail_1', '49004020',
            'match_code_other', '49006020',
            'default_mcid', 118),
        'season', jsonb_build_object('starts', '02-01', 'ends', '11-30', 'best_50m', 10, 'best_90m', 5),
        'payment_provider', 'square')
from platform.organisers o
where o.id = s.organiser_id and o.code = 'WASPS' and s.settings = '{}'::jsonb;

update platform.organisers set payment_provider = 'square'
where code = 'WASPS' and payment_provider = 'none';

-- First staff logins (attach to the login the first time each person signs in).
insert into platform.staff_roles (organiser_id, email, role)
select o.id, x.email, 'admin'
from (values ('WASRA', 'president@wasra.au'),
             ('WASRA', 'treasurer@wasra.au'),
             ('WASPS', 'captain@wasps.club')) x (org, email)
join platform.organisers o on o.code = x.org
on conflict do nothing;

commit;
