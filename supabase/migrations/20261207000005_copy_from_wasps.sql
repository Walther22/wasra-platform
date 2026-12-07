-- WASRA platform – 005: copy from the WASPS app
--
-- The WASPS Supabase is read (read-only) and its rows are dropped into
-- platform.wasps_staging as JSON, one row per table. Then
-- platform.copy_from_wasps_staging() files them into the platform:
--   members            -> people (memberT stays the master for names), FAL (admin-only),
--                         junior / official flags, WASPS club membership, fixed bays -> bay locks
--   membership_periods -> club_membership_periods for WASPS
--   class_mappings     -> class_mappings for WASPS
--   visitors           -> visitors (V numbers kept)
-- Events, entries, sign-ins and scores follow once WASPS has 2027 events.
-- Re-runnable: each run updates the same rows. Anything that needs a person goes to copy_issues.
--
-- The staged data itself is personal information and is never stored in this repository.
--
-- Run after 004. Safe to run more than once.

begin;

alter table platform.people add column if not exists is_junior boolean not null default false;
alter table platform.people add column if not exists can_be_official boolean not null default true;

create table if not exists platform.wasps_staging (
    kind text primary key check (kind in ('members', 'periods', 'classes', 'visitors')),
    payload jsonb not null check (jsonb_typeof(payload) = 'array'),
    loaded_at timestamptz not null default now()
);

-- No policies: only the database owner and copy function can touch it.
alter table platform.wasps_staging enable row level security;
revoke all on platform.wasps_staging from public, anon, authenticated;
grant all on platform.wasps_staging to service_role;

create or replace function platform.copy_from_wasps_staging()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_run bigint;
    v_wasps bigint;
    v_venue bigint;
    n integer;
    v_summary jsonb := '{}'::jsonb;
begin
    if not (platform.is_association_admin() or (auth.uid() is null and current_user in ('postgres', 'service_role'))) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only a WASRA administrator may run the copy.');
    end if;
    if not pg_try_advisory_xact_lock(hashtext('platform.copy_from_wasps')) then
        return jsonb_build_object('outcome', 'busy', 'message', 'A copy is already running.');
    end if;

    select id into v_wasps from platform.organisers where code = 'WASPS';
    select id into v_venue from platform.venues where code = 'WHITEMAN';

    insert into platform.copy_runs (source) values ('wasps') returning id into v_run;

    -- -------------------------------------------------------------------
    -- Members
    -- -------------------------------------------------------------------
    drop table if exists pg_temp._wm;
    create temp table _wm on commit drop as
    select (r ->> 0)::bigint as wasps_id,
           (r ->> 1)::integer as wasra_number,
           nullif(btrim(r ->> 2), '') as first_name,
           nullif(btrim(r ->> 3), '') as surname,
           nullif(btrim(r ->> 4), '') as preferred_name,
           nullif(regexp_replace(coalesce(r ->> 5, ''), '\s', '', 'g'), '') as fal,
           coalesce(r ->> 6, 'unknown') as fal_status,
           nullif(r ->> 7, '')::date as dob,
           nullif(btrim(r ->> 8), '') as membership_type,
           coalesce((r ->> 9)::boolean, true) as is_active,
           coalesce((r ->> 10)::boolean, false) as is_junior,
           coalesce((r ->> 11)::boolean, true) as can_be_official,
           nullif(r ->> 12, '')::smallint as fixed_bay,
           nullif(btrim(r ->> 13), '') as notes,
           nullif(btrim(r ->> 14), '') as club
    from platform.wasps_staging s, jsonb_array_elements(s.payload) r
    where s.kind = 'members' and (r ->> 1) ~ '^[0-9]+$';

    -- Names: memberT is the master. Different spellings are listed, not changed.
    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'members', w.wasra_number::text, 'wasps_name_differs',
           'WASRA number ' || w.wasra_number || ' is "' || coalesce(w.first_name || ' ', '') || w.surname ||
           '" in WASPS but "' || coalesce(p.first_name || ' ', '') || p.surname || '" in the register. The register name is kept.'
    from pg_temp._wm w join platform.people p on p.wasra_number = w.wasra_number
    where regexp_replace(lower(coalesce(w.first_name, '') || w.surname), '[^a-z]', '', 'g')
       <> regexp_replace(lower(coalesce(p.first_name, '') || p.surname), '[^a-z]', '', 'g');

    -- WASPS members with no name in memberT: added so WASPS keeps working, and listed.
    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'members', w.wasra_number::text, 'wasps_not_in_register',
           'WASRA number ' || w.wasra_number || ' (' || coalesce(w.first_name || ' ', '') || w.surname ||
           ') is a WASPS member but has no name in memberT. Added from WASPS; please check memberT.'
    from pg_temp._wm w
    where not exists (select 1 from platform.people p where p.wasra_number = w.wasra_number);

    insert into platform.people (wasra_number, first_name, surname, preferred_name, source, wasps_member_id, is_junior, can_be_official)
    select w.wasra_number, w.first_name, w.surname, w.preferred_name, 'wasps', w.wasps_id, w.is_junior, w.can_be_official
    from pg_temp._wm w
    where w.surname is not null
    on conflict (wasra_number) do update
    set preferred_name = coalesce(excluded.preferred_name, platform.people.preferred_name),
        wasps_member_id = excluded.wasps_member_id,
        is_junior = excluded.is_junior,
        can_be_official = excluded.can_be_official
    where (platform.people.wasps_member_id, platform.people.is_junior, platform.people.can_be_official,
           platform.people.preferred_name)
          is distinct from
          (excluded.wasps_member_id, excluded.is_junior, excluded.can_be_official,
           coalesce(excluded.preferred_name, platform.people.preferred_name));
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('wasps_members', (select count(*) from pg_temp._wm),
                                                 'people_added_or_changed', n);

    -- Firearms authority (admin-only). WASPS is where FAL numbers are kept.
    insert into platform.people_private (person_id, firearms_authority, firearms_authority_status, date_of_birth)
    select p.id, w.fal,
           case when w.fal_status in ('recorded', 'collect', 'not_required') then w.fal_status
                when w.fal is not null then 'recorded' else 'unknown' end,
           w.dob
    from pg_temp._wm w join platform.people p on p.wasra_number = w.wasra_number
    on conflict (person_id) do update
    set firearms_authority = coalesce(excluded.firearms_authority, platform.people_private.firearms_authority),
        firearms_authority_status = excluded.firearms_authority_status,
        date_of_birth = coalesce(platform.people_private.date_of_birth, excluded.date_of_birth)
    where (platform.people_private.firearms_authority, platform.people_private.firearms_authority_status)
          is distinct from (coalesce(excluded.firearms_authority, platform.people_private.firearms_authority),
                            excluded.firearms_authority_status);

    -- WASPS club membership (home club is still decided by memberT).
    insert into platform.club_memberships (person_id, organiser_id, membership_type)
    select p.id, v_wasps, w.membership_type
    from pg_temp._wm w join platform.people p on p.wasra_number = w.wasra_number
    on conflict (person_id, organiser_id) do update
    set membership_type = excluded.membership_type
    where platform.club_memberships.membership_type is distinct from excluded.membership_type;

    insert into platform.credentials (person_id, credential_type, credential_value)
    select p.id, 'wasra_card', p.wasra_number::text
    from pg_temp._wm w join platform.people p on p.wasra_number = w.wasra_number
    on conflict (credential_value) do nothing;

    -- Fixed bays become admin-only bay locks for WASPS at Whiteman Park.
    insert into platform.bay_locks (person_id, bay_number, organiser_id, venue_id, reason, created_by)
    select p.id, w.fixed_bay, v_wasps, v_venue, 'Fixed bay carried over from the WASPS app. Admin: record the reason.', null
    from pg_temp._wm w join platform.people p on p.wasra_number = w.wasra_number
    where w.fixed_bay is not null
      and not exists (select 1 from platform.bay_locks bl
                      where bl.person_id = p.id and bl.organiser_id = v_wasps and bl.is_active);
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('bay_locks_added', n);

    -- -------------------------------------------------------------------
    -- Membership periods
    -- -------------------------------------------------------------------
    insert into platform.club_membership_periods (
        person_id, organiser_id, membership_year, membership_type, entry_date, renewal_status,
        membership_category, championship_eligible, may_shoot, fee_paid, fee_paid_date, notes)
    select p.id, v_wasps, r ->> 1, nullif(r ->> 2, ''), nullif(r ->> 3, '')::date, coalesce(r ->> 4, 'unknown'),
           nullif(r ->> 5, ''), coalesce((r ->> 6)::boolean, false), coalesce((r ->> 7)::boolean, true),
           coalesce((r ->> 8)::boolean, false), nullif(r ->> 9, '')::date, nullif(r ->> 10, '')
    from platform.wasps_staging s
    cross join jsonb_array_elements(s.payload) r
    join platform.people p on p.wasps_member_id = (r ->> 0)::bigint
    where s.kind = 'periods'
    on conflict (person_id, organiser_id, membership_year) do update
    set membership_type = excluded.membership_type,
        entry_date = excluded.entry_date,
        renewal_status = excluded.renewal_status,
        membership_category = excluded.membership_category,
        championship_eligible = excluded.championship_eligible,
        may_shoot = excluded.may_shoot,
        fee_paid = excluded.fee_paid,
        fee_paid_date = excluded.fee_paid_date,
        notes = excluded.notes;
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('membership_periods', n);

    -- -------------------------------------------------------------------
    -- Classes and visitors
    -- -------------------------------------------------------------------
    insert into platform.class_mappings (organiser_id, source_shooting_class, shooting_class, distance, fkcid, mcid, is_active, wasps_id)
    select v_wasps, r ->> 1, r ->> 2, r ->> 3, nullif(r ->> 4, '')::integer, nullif(r ->> 5, '')::integer,
           coalesce((r ->> 6)::boolean, true), (r ->> 0)::bigint
    from platform.wasps_staging s, jsonb_array_elements(s.payload) r
    where s.kind = 'classes'
    on conflict (wasps_id) where wasps_id is not null do update
    set source_shooting_class = excluded.source_shooting_class, shooting_class = excluded.shooting_class,
        distance = excluded.distance, fkcid = excluded.fkcid, mcid = excluded.mcid, is_active = excluded.is_active;
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('classes', n);

    insert into platform.visitors (temporary_number, first_name, surname, date_of_birth, firearms_authority,
                                   firearms_authority_status, declaration_received, is_active, notes,
                                   first_organiser_id, wasps_visitor_id, created_by)
    select r ->> 1, r ->> 2, r ->> 3, nullif(r ->> 4, '')::date, nullif(r ->> 5, ''), coalesce(r ->> 6, 'unknown'),
           coalesce((r ->> 7)::boolean, false), coalesce((r ->> 8)::boolean, true), nullif(r ->> 9, ''),
           v_wasps, (r ->> 0)::bigint, null
    from platform.wasps_staging s, jsonb_array_elements(s.payload) r
    where s.kind = 'visitors'
    on conflict (wasps_visitor_id) do update
    set first_name = excluded.first_name, surname = excluded.surname, date_of_birth = excluded.date_of_birth,
        firearms_authority = excluded.firearms_authority, firearms_authority_status = excluded.firearms_authority_status,
        declaration_received = excluded.declaration_received, is_active = excluded.is_active, notes = excluded.notes;
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('visitors', n);

    -- New platform visitors continue after the highest V number.
    perform setval('platform.visitor_number_seq',
                   greatest(coalesce((select max(substring(temporary_number from 2)::bigint) from platform.visitors), 0), 1));

    v_summary := v_summary || jsonb_build_object(
        'issues', coalesce((select jsonb_object_agg(issue_code, c) from (
                      select issue_code, count(*) c from platform.copy_issues where run_id = v_run group by issue_code) i),
                  '{}'::jsonb));

    update platform.copy_runs set finished_at = now(), summary = v_summary where id = v_run;
    return jsonb_build_object('outcome', 'copied', 'run_id', v_run) || v_summary;
end;
$$;

revoke all on function platform.copy_from_wasps_staging() from public, anon;
grant execute on function platform.copy_from_wasps_staging() to authenticated, service_role;

commit;
