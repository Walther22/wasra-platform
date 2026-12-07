-- WASRA platform – 004: events, entries, bays, volunteers, sign-in, visitors, scores
--
-- The WASPS tables, rebuilt for many organisers:
--   * every event belongs to an organiser and a venue;
--   * several organisers can run events on the same date (WASPS allowed one per date);
--   * detail numbers are checked against the event's own detail count (WASPS capped them at 4);
--   * entries point at people in the shared register (or a visitor).
-- The screens and functions that use these tables come in later migrations.
--
-- Run after 003. Safe to run more than once.

begin;

-- ---------------------------------------------------------------------------
-- Classes (shared by everyone, or specific to one organiser)
-- ---------------------------------------------------------------------------
create table if not exists platform.class_mappings (
    id bigint generated always as identity primary key,
    organiser_id bigint references platform.organisers (id) on delete cascade,  -- null = all organisers
    source_shooting_class text not null,       -- what the entry form shows
    shooting_class text not null,              -- the class results are grouped by
    distance text not null,
    fkcid integer,                             -- Access class id
    mcid integer,                              -- Meyton class id
    is_active boolean not null default true,
    wasps_id bigint,
    created_at timestamptz not null default now()
);

create unique index if not exists class_mappings_unique
    on platform.class_mappings (coalesce(organiser_id, 0), source_shooting_class, lower(distance));
create unique index if not exists class_mappings_wasps_id on platform.class_mappings (wasps_id) where wasps_id is not null;

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
create table if not exists platform.events (
    id bigint generated always as identity primary key,
    organiser_id bigint not null references platform.organisers (id),
    venue_id bigint references platform.venues (id),
    event_date date not null,
    name text not null check (btrim(name) <> ''),
    event_type text not null default 'weekly_competition'
        check (event_type in ('weekly_competition', 'friday_competition', 'special_competition', 'state_event', 'practice', 'test')),
    description text,
    discipline text,
    start_time time,
    end_time time,
    detail_count smallint not null default 4 check (detail_count between 1 and 50),
    bay_mode text not null default 'fixed_per_event' check (bay_mode in ('fixed_per_event', 'rotate')),
    status text not null default 'draft' check (status in ('draft', 'open', 'finalised', 'archived')),
    calendar_status text not null default 'scheduled'
        check (calendar_status in ('scheduled', 'open', 'closed', 'finalised', 'cancelled')),
    entries_open boolean not null default false,
    sign_in_open boolean not null default false,
    is_active_event boolean not null default false,
    is_test boolean not null default false,
    allow_walk_ins boolean not null default true,
    allow_visitors boolean not null default true,
    nominations_required boolean not null default true,
    assignments_required boolean not null default true,
    created_by uuid default auth.uid(),
    opened_by uuid, opened_at timestamptz,
    closed_by uuid, closed_at timestamptz,
    finalised_by uuid, finalised_at timestamptz,
    wasps_event_id bigint unique,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (end_time is null or start_time is null or end_time > start_time)
);

create index if not exists events_organiser_date_idx on platform.events (organiser_id, event_date);
create unique index if not exists events_unique_name_per_day on platform.events (organiser_id, event_date, lower(name));
-- One "active" event per organiser (the one the sign-in desk opens by default).
create unique index if not exists events_one_active_per_organiser on platform.events (organiser_id) where is_active_event;

-- ---------------------------------------------------------------------------
-- Visitors (people without a WASRA number). Kept by the platform, any club.
-- ---------------------------------------------------------------------------
create sequence if not exists platform.visitor_number_seq;

create or replace function platform.next_visitor_number()
returns text
language sql
volatile
security definer
set search_path = ''
as $$
    select 'V' || lpad(nextval('platform.visitor_number_seq')::text, 5, '0')
$$;

create table if not exists platform.visitors (
    id bigint generated always as identity primary key,
    temporary_number text not null unique default platform.next_visitor_number() check (temporary_number ~ '^V[0-9]{5,}$'),
    first_name text not null check (btrim(first_name) <> ''),
    surname text not null check (btrim(surname) <> ''),
    date_of_birth date,
    firearms_authority text,
    firearms_authority_status text not null default 'unknown'
        check (firearms_authority_status in ('recorded', 'declaration', 'collect', 'not_required', 'unknown')),
    declaration_received boolean not null default false,
    is_active boolean not null default true,
    notes text,
    first_organiser_id bigint references platform.organisers (id),
    wasps_visitor_id bigint unique,
    created_by uuid default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists visitors_name_idx on platform.visitors (lower(surname), lower(first_name));

-- ---------------------------------------------------------------------------
-- Entries
-- ---------------------------------------------------------------------------
-- What people submitted on the entry form, before allocation.
create table if not exists platform.entry_submissions (
    id bigint generated always as identity primary key,
    event_id bigint not null references platform.events (id) on delete cascade,
    person_id bigint references platform.people (id),
    wasra_number integer,
    is_visitor boolean not null default false,
    first_name text not null,
    surname text not null,
    target_type text not null check (target_type in ('Electronic', 'Paper')),
    distance text not null,
    shooting_class text not null,
    position text not null default '',
    volunteer_role text,
    sharing_with text,
    submitted_at timestamptz not null default now(),
    wasps_submission_id bigint unique
);

create index if not exists entry_submissions_event_idx on platform.entry_submissions (event_id);
create unique index if not exists entry_submissions_member_once
    on platform.entry_submissions (event_id, wasra_number) where wasra_number is not null;
create unique index if not exists entry_submissions_visitor_once
    on platform.entry_submissions (event_id, lower(first_name), lower(surname)) where wasra_number is null;

-- The allocated entry list for an event (WASPS weekly_entries).
create table if not exists platform.entries (
    id bigint generated always as identity primary key,
    event_id bigint not null references platform.events (id) on delete cascade,
    organiser_id bigint not null references platform.organisers (id),   -- kept equal to the event's (trigger below)
    person_id bigint references platform.people (id),
    visitor_id bigint references platform.visitors (id),
    entry_name text not null,
    first_name_snapshot text,
    surname_snapshot text,
    wasra_number_snapshot integer,
    target_type text not null check (target_type in ('E', 'P')),
    distance text not null,
    class_mapping_id bigint references platform.class_mappings (id),
    shooting_class_snapshot text,
    position text,
    championship_score_eligible boolean not null default false,
    entry_type text not null default 'booking' check (entry_type in ('booking', 'late_entry', 'visitor', 'historical')),
    volunteer_preference text,
    sharing_with_text text,
    sharing_partner_entry_id bigint references platform.entries (id) on delete set null,
    attendance_status text not null default 'expected'
        check (attendance_status in ('expected', 'signed_in', 'withdrawn', 'no_show', 'did_not_start')),
    source_booking_id text,
    source_ticket_number text,
    weid integer,                              -- Meyton StartNr
    import_row_number integer,
    import_warning text,
    wasps_entry_id bigint unique,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists entries_event_idx on platform.entries (event_id);
create index if not exists entries_person_idx on platform.entries (person_id);
create unique index if not exists entries_ticket_per_event on platform.entries (event_id, source_ticket_number) where source_ticket_number is not null;
create unique index if not exists entries_weid_per_organiser on platform.entries (organiser_id, weid) where weid is not null;

create table if not exists platform.bay_assignments (
    id bigint generated always as identity primary key,
    entry_id bigint not null references platform.entries (id) on delete cascade,
    detail_number smallint not null check (detail_number between 1 and 50),
    bay_number smallint not null check (bay_number between 1 and 200),
    assignment_type text not null default 'automatic' check (assignment_type in ('automatic', 'fixed', 'locked', 'shared', 'manual')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (entry_id, detail_number)
);

create table if not exists platform.volunteer_assignments (
    id bigint generated always as identity primary key,
    event_id bigint not null references platform.events (id) on delete cascade,
    detail_number smallint not null check (detail_number between 1 and 50),
    role text not null,
    person_id bigint references platform.people (id),
    entry_id bigint references platform.entries (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (event_id, detail_number, role)
);

-- ---------------------------------------------------------------------------
-- Sign-in (one attendance record for events)
-- ---------------------------------------------------------------------------
create table if not exists platform.sign_ins (
    id bigint generated always as identity primary key,
    event_id bigint not null references platform.events (id) on delete cascade,
    entry_id bigint references platform.entries (id) on delete cascade,
    person_id bigint references platform.people (id),
    status text not null default 'signed_in'
        check (status in ('signed_in', 'attendance_only', 'late_entry', 'visitor', 'withdrawn', 'no_show', 'cancelled')),
    scanned_value text,
    signed_in_at timestamptz not null default now(),
    signed_in_by uuid default auth.uid(),
    warning_code text,
    warning_acknowledged_at timestamptz,
    warning_acknowledged_by uuid,
    notes text,
    wasps_sign_in_id bigint unique,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create unique index if not exists sign_ins_one_per_entry on platform.sign_ins (event_id, entry_id) where entry_id is not null;
create index if not exists sign_ins_event_idx on platform.sign_ins (event_id);

create table if not exists platform.event_visitors (
    id bigint generated always as identity primary key,
    event_id bigint not null references platform.events (id) on delete cascade,
    visitor_id bigint not null references platform.visitors (id),
    full_name text not null,
    date_of_birth date,
    firearms_authority text,
    firearms_authority_status text not null default 'unknown'
        check (firearms_authority_status in ('recorded', 'declaration', 'collect', 'not_required', 'unknown')),
    wapol_declaration_completed boolean not null default false,
    host_person_id bigint references platform.people (id),
    assigned_bay smallint check (assigned_bay is null or assigned_bay between 1 and 200),
    signed_in_at timestamptz not null default now(),
    signed_in_by uuid default auth.uid(),
    notes text,
    wasps_event_visitor_id bigint unique,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (event_id, visitor_id)
);

-- ---------------------------------------------------------------------------
-- Scores and seasons
-- ---------------------------------------------------------------------------
create table if not exists platform.scores (
    id bigint generated always as identity primary key,
    event_id bigint not null references platform.events (id) on delete cascade,
    entry_id bigint not null references platform.entries (id) on delete cascade,
    detail smallint not null check (detail between 1 and 50),
    score numeric not null check (score between 0 and 1000),
    inners integer check (inners is null or inners between 0 and 200),
    source text not null check (source in ('meyton', 'manual', 'access', 'copy')),
    meyton_list text,
    shot_at timestamptz,
    entered_by uuid default auth.uid(),
    entered_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (entry_id, detail)
);

create index if not exists scores_event_idx on platform.scores (event_id);

create table if not exists platform.score_seasons (
    organiser_id bigint not null references platform.organisers (id) on delete cascade,
    season integer not null check (season between 2000 and 2100),
    starts_on date not null,
    ends_on date not null,
    best_50m integer not null default 10 check (best_50m > 0),
    best_90m integer not null default 5 check (best_90m > 0),
    primary key (organiser_id, season),
    check (ends_on > starts_on)
);

-- ---------------------------------------------------------------------------
-- Consistency triggers
-- ---------------------------------------------------------------------------
-- An entry's organiser always matches its event's.
create or replace function platform.entries_set_organiser()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    select e.organiser_id into new.organiser_id from platform.events e where e.id = new.event_id;
    return new;
end;
$$;

drop trigger if exists entries_set_organiser on platform.entries;
create trigger entries_set_organiser before insert or update of event_id on platform.entries
    for each row execute function platform.entries_set_organiser();

-- Detail numbers must fit the event (e.g. 1–4 for a WASPS night).
create or replace function platform.check_detail_number()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    v_detail integer;
    v_count integer;
begin
    if tg_table_name = 'bay_assignments' then
        v_detail := new.detail_number;
        select e.detail_count into v_count from platform.entries en join platform.events e on e.id = en.event_id where en.id = new.entry_id;
    elsif tg_table_name = 'volunteer_assignments' then
        v_detail := new.detail_number;
        select e.detail_count into v_count from platform.events e where e.id = new.event_id;
    else
        v_detail := new.detail;
        select e.detail_count into v_count from platform.events e where e.id = new.event_id;
    end if;
    if v_count is not null and v_detail > v_count then
        raise exception 'Detail % is outside this event (it has % details).', v_detail, v_count using errcode = '23514';
    end if;
    return new;
end;
$$;

drop trigger if exists bay_assignments_detail on platform.bay_assignments;
create trigger bay_assignments_detail before insert or update on platform.bay_assignments
    for each row execute function platform.check_detail_number();
drop trigger if exists volunteer_assignments_detail on platform.volunteer_assignments;
create trigger volunteer_assignments_detail before insert or update on platform.volunteer_assignments
    for each row execute function platform.check_detail_number();
drop trigger if exists scores_detail on platform.scores;
create trigger scores_detail before insert or update on platform.scores
    for each row execute function platform.check_detail_number();

-- A score's event must be its entry's event.
create or replace function platform.scores_check_event()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if not exists (select 1 from platform.entries en where en.id = new.entry_id and en.event_id = new.event_id) then
        raise exception 'That entry is not in this event.' using errcode = '23514';
    end if;
    return new;
end;
$$;

drop trigger if exists scores_check_event on platform.scores;
create trigger scores_check_event before insert or update on platform.scores
    for each row execute function platform.scores_check_event();

do $do$
declare
    t text;
begin
    foreach t in array array['events', 'visitors', 'entries', 'bay_assignments', 'volunteer_assignments',
                             'sign_ins', 'event_visitors', 'scores']
    loop
        execute format('drop trigger if exists %I on platform.%I', t || '_touch', t);
        execute format('create trigger %I before update on platform.%I for each row execute function platform.touch_updated_at()',
                       t || '_touch', t);
    end loop;
end
$do$;

-- ---------------------------------------------------------------------------
-- Access helpers
-- ---------------------------------------------------------------------------
create or replace function platform.event_organiser(p_event_id bigint)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
    select organiser_id from platform.events where id = p_event_id
$$;

-- Staff of the event's organiser with one of the given roles (WASRA admins always).
create or replace function platform.can_for_event(p_event_id bigint, p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select platform.is_association_admin()
        or platform.has_role(platform.event_organiser(p_event_id), p_roles)
$$;

-- Admin or organiser anywhere (visitors are shared between clubs).
create or replace function platform.is_organiser_anywhere()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from platform.my_roles() r where r.role in ('admin', 'organiser'))
$$;

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------
do $do$
declare
    t text;
begin
    foreach t in array array['class_mappings', 'events', 'visitors', 'entry_submissions', 'entries',
                             'bay_assignments', 'volunteer_assignments', 'sign_ins', 'event_visitors',
                             'scores', 'score_seasons']
    loop
        execute format('alter table platform.%I enable row level security', t);
    end loop;
end
$do$;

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

-- Classes: everyone signed in reads; WASRA admins keep the shared list, club admins their own.
select pg_temp.policy('class_mappings', 'class_mappings_read', 'select', 'true');
select pg_temp.policy('class_mappings', 'class_mappings_write', 'all',
    'platform.is_association_admin() or (organiser_id is not null and platform.has_role(organiser_id, array[''admin'', ''organiser'']))');

-- Events: the organiser's staff; changes by its admins and organisers.
select pg_temp.policy('events', 'events_read', 'select',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('events', 'events_write', 'all',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin'', ''organiser''])');

-- Visitors: admins and organisers of any club (sign-in desks search through a function).
select pg_temp.policy('visitors', 'visitors_staff', 'all', 'platform.is_association_admin() or platform.is_organiser_anywhere()');

-- Everything that hangs off an event.
select pg_temp.policy('entry_submissions', 'entry_submissions_read', 'select',
    'platform.can_for_event(event_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('entry_submissions', 'entry_submissions_write', 'all',
    'platform.can_for_event(event_id, array[''admin'', ''organiser''])');

select pg_temp.policy('entries', 'entries_read', 'select',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('entries', 'entries_write', 'all',
    'platform.can_for_event(event_id, array[''admin'', ''organiser''])');

select pg_temp.policy('bay_assignments', 'bay_assignments_read', 'select',
    'exists (select 1 from platform.entries en where en.id = bay_assignments.entry_id)');
select pg_temp.policy('bay_assignments', 'bay_assignments_write', 'all',
    'exists (select 1 from platform.entries en where en.id = bay_assignments.entry_id
             and platform.can_for_event(en.event_id, array[''admin'', ''organiser'']))');

select pg_temp.policy('volunteer_assignments', 'volunteer_assignments_read', 'select',
    'platform.can_for_event(event_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('volunteer_assignments', 'volunteer_assignments_write', 'all',
    'platform.can_for_event(event_id, array[''admin'', ''organiser''])');

select pg_temp.policy('sign_ins', 'sign_ins_read', 'select',
    'platform.can_for_event(event_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('sign_ins', 'sign_ins_write', 'all',
    'platform.can_for_event(event_id, array[''admin'', ''organiser'', ''sign_in''])');

select pg_temp.policy('event_visitors', 'event_visitors_read', 'select',
    'platform.can_for_event(event_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('event_visitors', 'event_visitors_write', 'all',
    'platform.can_for_event(event_id, array[''admin'', ''organiser'', ''sign_in''])');

-- Scores: staff read; admins and organisers enter. Members see theirs through functions.
select pg_temp.policy('scores', 'scores_read', 'select',
    'platform.can_for_event(event_id, array[''admin'', ''organiser'', ''sign_in'', ''read_only''])');
select pg_temp.policy('scores', 'scores_write', 'all',
    'platform.can_for_event(event_id, array[''admin'', ''organiser''])');

select pg_temp.policy('score_seasons', 'score_seasons_read', 'select', 'true');
select pg_temp.policy('score_seasons', 'score_seasons_write', 'all',
    'platform.is_association_admin() or platform.has_role(organiser_id, array[''admin''])');

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
grant select, insert, update, delete on
    platform.class_mappings, platform.events, platform.visitors, platform.entry_submissions,
    platform.entries, platform.bay_assignments, platform.volunteer_assignments, platform.sign_ins,
    platform.event_visitors, platform.scores, platform.score_seasons
    to authenticated;
grant all on all tables in schema platform to service_role;
grant usage on sequence platform.visitor_number_seq to authenticated, service_role;
revoke all on all tables in schema platform from anon;

revoke all on function platform.next_visitor_number(), platform.event_organiser(bigint),
    platform.can_for_event(bigint, text[]), platform.is_organiser_anywhere() from public, anon;
grant execute on function platform.next_visitor_number(), platform.event_organiser(bigint),
    platform.can_for_event(bigint, text[]), platform.is_organiser_anywhere() to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Starting data: the WASPS 2027 season (1 Feb – 30 Nov, best 10 at 50m, best 5 at 90m)
-- ---------------------------------------------------------------------------
insert into platform.score_seasons (organiser_id, season, starts_on, ends_on, best_50m, best_90m)
select id, 2027, date '2027-02-01', date '2027-11-30', 10, 5
from platform.organisers where code = 'WASPS'
on conflict do nothing;

commit;
