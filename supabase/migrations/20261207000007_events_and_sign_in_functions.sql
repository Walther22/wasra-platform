-- WASRA platform – 007: event and sign-in functions
--
-- The WASPS sign-in functions, rebuilt for many organisers. Same names, inputs and
-- answers as WASPS where possible, so the existing screens move across with small changes.
-- Every function checks the caller's role for the event's organiser.
--
-- Run after 006. Safe to run more than once.

begin;

-- WASPS keeps the FAL given on the booking with the entry.
alter table platform.entries add column if not exists firearms_authority_snapshot text;

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------
create or replace function platform.display_name(p_person_id bigint)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select concat_ws(' ', coalesce(nullif(p.preferred_name, ''), p.first_name), p.surname)
    from platform.people p where p.id = p_person_id
$$;

-- Membership status for an organiser's event: the club's own year if it keeps one,
-- otherwise paid WASRA membership for the current financial year.
create or replace function platform.membership_status(p_person_id bigint, p_organiser_id bigint)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        (select cmp.renewal_status from platform.club_membership_periods cmp
         where cmp.person_id = p_person_id and cmp.organiser_id = p_organiser_id
         order by cmp.membership_year desc, cmp.id desc limit 1),
        case when platform.is_current_member(p_person_id) then 'current' else 'unknown' end)
$$;

create or replace function platform.fal_display(p_person_id bigint, p_snapshot text default null)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when nullif(btrim(coalesce(p_snapshot, '')), '') is not null then 'Recorded'
        when pp.firearms_authority_status = 'recorded' or nullif(btrim(coalesce(pp.firearms_authority, '')), '') is not null then 'Recorded'
        when pp.firearms_authority_status = 'not_required' then 'Not required'
        else 'Collect FAL'
    end
    from (select 1) x
    left join platform.people_private pp on pp.person_id = p_person_id
$$;

create or replace function platform.sign_in_warning(p_fal text, p_status text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when p_fal = 'Collect FAL' then 'collect_fal'
        when p_status in ('renewal_required', 'not_member') then 'membership_' || p_status
        else null
    end
$$;

-- The event a sign-in desk means when it does not say: the one open, active event it can see.
create or replace function platform.pick_open_event(p_event_id bigint)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(p_event_id, (
        select case when count(*) = 1 then max(e.id) end
        from platform.events e
        where e.status = 'open' and e.sign_in_open and e.is_active_event
          and platform.can_for_event(e.id, array['admin', 'organiser', 'sign_in'])))
$$;

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
create or replace function platform.create_calendar_event(
    p_organiser_id bigint,
    p_event_date date,
    p_name text,
    p_event_type text default 'weekly_competition',
    p_start_time time default null,
    p_end_time time default null,
    p_description text default null,
    p_discipline text default null,
    p_venue_id bigint default null,
    p_detail_count integer default null,
    p_make_active boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
    v_details integer;
    v_venue bigint;
begin
    if not (platform.is_association_admin() or platform.has_role(p_organiser_id, array['admin', 'organiser'])) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may create events.');
    end if;
    if p_event_date is null or nullif(btrim(coalesce(p_name, '')), '') is null then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Event date and name are required.');
    end if;
    if p_event_type not in ('weekly_competition', 'friday_competition', 'special_competition', 'state_event', 'practice', 'test') then
        return jsonb_build_object('outcome', 'invalid_event_type', 'message', 'The selected event type is invalid.');
    end if;
    if p_start_time is not null and p_end_time is not null and p_end_time <= p_start_time then
        return jsonb_build_object('outcome', 'invalid_times', 'message', 'End time must be later than start time.');
    end if;
    if exists (select 1 from platform.events where organiser_id = p_organiser_id and event_date = p_event_date
               and lower(name) = lower(btrim(p_name))) then
        return jsonb_build_object('outcome', 'event_already_exists', 'message', 'An event with this date and name already exists.');
    end if;

    v_details := coalesce(p_detail_count,
        (select (s.settings ->> 'detail_count')::integer from platform.organiser_settings s where s.organiser_id = p_organiser_id), 4);
    v_venue := coalesce(p_venue_id,
        (select ov.venue_id from platform.organiser_venues ov where ov.organiser_id = p_organiser_id order by ov.is_home desc limit 1));

    if p_make_active then
        update platform.events set is_active_event = false where organiser_id = p_organiser_id and is_active_event;
    end if;

    insert into platform.events (organiser_id, venue_id, event_date, name, event_type, description, discipline,
                                 start_time, end_time, detail_count, status, calendar_status, sign_in_open,
                                 is_active_event, is_test, nominations_required, assignments_required, entries_open)
    values (p_organiser_id, v_venue, p_event_date, btrim(p_name), p_event_type,
            nullif(btrim(coalesce(p_description, '')), ''), nullif(btrim(coalesce(p_discipline, '')), ''),
            p_start_time, p_end_time, v_details, 'open',
            case when p_make_active then 'open' else 'scheduled' end, p_make_active, p_make_active,
            p_event_type = 'test',
            p_event_type in ('weekly_competition', 'special_competition', 'state_event'),
            p_event_type in ('weekly_competition', 'special_competition', 'state_event'),
            false)
    returning * into v_event;

    return jsonb_build_object('outcome', 'event_created', 'message', 'Calendar event created successfully.',
        'event_id', v_event.id, 'event_date', v_event.event_date, 'name', v_event.name,
        'event_type', v_event.event_type, 'calendar_status', v_event.calendar_status,
        'is_active_event', v_event.is_active_event, 'assignments_required', v_event.assignments_required);
end;
$$;

create or replace function platform.set_event_sign_in_state(p_event_id bigint, p_open boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may open or close sign-in.');
    end if;
    select * into v_event from platform.events where id = p_event_id for update;
    if v_event.id is null then
        return jsonb_build_object('outcome', 'event_not_found', 'message', 'The selected event could not be found.');
    end if;
    if v_event.calendar_status in ('finalised', 'cancelled') then
        return jsonb_build_object('outcome', 'event_locked', 'message', 'A finalised or cancelled event cannot be reopened.');
    end if;

    if p_open then
        update platform.events set is_active_event = false
        where organiser_id = v_event.organiser_id and is_active_event and id <> v_event.id;
        update platform.events
        set status = 'open', sign_in_open = true, calendar_status = 'open', is_active_event = true,
            opened_by = auth.uid(), opened_at = now(), closed_by = null, closed_at = null
        where id = v_event.id returning * into v_event;
    else
        update platform.events
        set sign_in_open = false, calendar_status = 'closed', is_active_event = false,
            closed_by = auth.uid(), closed_at = now()
        where id = v_event.id returning * into v_event;
    end if;

    return jsonb_build_object(
        'outcome', case when p_open then 'event_opened' else 'event_closed' end,
        'message', case when p_open then 'Event sign-in opened.' else 'Event sign-in closed.' end,
        'event_id', v_event.id, 'event_date', v_event.event_date, 'name', v_event.name,
        'calendar_status', v_event.calendar_status, 'sign_in_open', v_event.sign_in_open,
        'is_active_event', v_event.is_active_event);
end;
$$;

create or replace function platform.set_active_event(p_event_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may select the active event.');
    end if;
    select * into v_event from platform.events where id = p_event_id for update;
    if v_event.id is null then
        return jsonb_build_object('outcome', 'event_not_found', 'message', 'The selected event could not be found.');
    end if;
    if v_event.calendar_status in ('finalised', 'cancelled') then
        return jsonb_build_object('outcome', 'event_not_selectable', 'message', 'A finalised or cancelled event cannot be made active.');
    end if;
    update platform.events set is_active_event = false
    where organiser_id = v_event.organiser_id and is_active_event and id <> v_event.id;
    update platform.events set is_active_event = true where id = v_event.id returning * into v_event;
    return jsonb_build_object('outcome', 'active_event_selected', 'message', 'Active event selected.',
        'event_id', v_event.id, 'event_date', v_event.event_date, 'name', v_event.name,
        'calendar_status', v_event.calendar_status, 'sign_in_open', v_event.sign_in_open);
end;
$$;

create or replace function platform.set_entries_open(p_event_id bigint, p_open boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may do this.');
    end if;
    update platform.events set entries_open = coalesce(p_open, false) where id = p_event_id;
    if not found then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;
    return jsonb_build_object('outcome', 'ok', 'entries_open', coalesce(p_open, false));
end;
$$;

-- Events the caller can manage, newest first (organiser screens).
create or replace function platform.list_recent_events(p_organiser_id bigint default null, p_limit integer default 40)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('outcome', 'ok', 'events', coalesce(jsonb_agg(x order by x.event_date desc, x.id desc), '[]'::jsonb))
    from (
        select e.id, e.organiser_id, o.code as organiser_code, e.event_date, e.name, e.event_type,
               e.status, e.calendar_status, e.sign_in_open, e.entries_open, e.is_active_event, e.detail_count,
               (select count(*) from platform.entries en where en.event_id = e.id) as entries,
               (select count(*) from platform.entry_submissions s where s.event_id = e.id) as submissions
        from platform.events e join platform.organisers o on o.id = e.organiser_id
        where (p_organiser_id is null or e.organiser_id = p_organiser_id)
          and platform.can_for_event(e.id, array['admin', 'organiser', 'sign_in', 'read_only'])
        order by e.event_date desc, e.id desc
        limit greatest(1, least(coalesce(p_limit, 40), 200))
    ) x
$$;

-- ---------------------------------------------------------------------------
-- Sign-in
-- ---------------------------------------------------------------------------
create or replace function platform.event_roster(p_event_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when not platform.can_for_event(p_event_id, array['admin', 'organiser', 'sign_in', 'read_only'])
        then jsonb_build_object('outcome', 'not_authorised')
        else jsonb_build_object('outcome', 'ok', 'rows', coalesce((
            select jsonb_agg(r order by r.competitor_name)
            from (
                select en.id as weekly_entry_id, en.event_id, e.event_date,
                       coalesce(p.wasra_number, en.wasra_number_snapshot) as wasra_number,
                       coalesce(nullif(btrim(en.entry_name), ''), platform.display_name(en.person_id), 'Unknown competitor') as competitor_name,
                       platform.fal_display(en.person_id, en.firearms_authority_snapshot) as firearms_authority_display,
                       en.target_type, en.distance,
                       coalesce(cm.shooting_class, en.shooting_class_snapshot) as shooting_class, en.position,
                       max(ba.bay_number) filter (where ba.detail_number = 1) as d1,
                       max(ba.bay_number) filter (where ba.detail_number = 2) as d2,
                       max(ba.bay_number) filter (where ba.detail_number = 3) as d3,
                       max(ba.bay_number) filter (where ba.detail_number = 4) as d4,
                       jsonb_object_agg(ba.detail_number::text, ba.bay_number) filter (where ba.id is not null) as bays,
                       (select string_agg(distinct va.role, ', ') from platform.volunteer_assignments va
                        where va.event_id = en.event_id and (va.entry_id = en.id or va.person_id = en.person_id)) as volunteer_role,
                       (select string_agg(distinct 'D' || va.detail_number, ', ') from platform.volunteer_assignments va
                        where va.event_id = en.event_id and (va.entry_id = en.id or va.person_id = en.person_id)) as volunteer_detail,
                       en.attendance_status, si.signed_in_at, si.warning_code
                from platform.entries en
                join platform.events e on e.id = en.event_id
                left join platform.people p on p.id = en.person_id
                left join platform.class_mappings cm on cm.id = en.class_mapping_id
                left join platform.bay_assignments ba on ba.entry_id = en.id
                left join platform.sign_ins si on si.event_id = en.event_id and si.entry_id = en.id
                where en.event_id = p_event_id and en.attendance_status <> 'withdrawn'
                group by en.id, e.event_date, p.wasra_number, cm.shooting_class, si.signed_in_at, si.warning_code
            ) r), '[]'::jsonb))
    end
$$;

create or replace function platform.scan_member(p_scanned_value text, p_event_id bigint default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_scan text := btrim(coalesce(p_scanned_value, ''));
    v_event platform.events%rowtype;
    v_person platform.people%rowtype;
    v_entry platform.entries%rowtype;
    v_existing platform.sign_ins%rowtype;
    v_sign_in platform.sign_ins%rowtype;
    v_status text;
    v_fal text;
    v_warning text;
    v_name text;
    v_d integer[];
    v_bays jsonb;
    v_role text;
    v_role_detail text;
    v_event_id bigint := platform.pick_open_event(p_event_id);
begin
    if v_event_id is null then
        return jsonb_build_object('outcome', 'event_not_open', 'message', 'No event is currently open for sign-in. Choose the event first.');
    end if;
    if not platform.can_for_event(v_event_id, array['admin', 'organiser', 'sign_in']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'This account is not authorised to record sign-ins.');
    end if;
    if v_scan = '' then
        return jsonb_build_object('outcome', 'invalid_scan', 'message', 'No membership card value was received.');
    end if;

    select * into v_event from platform.events where id = v_event_id and status = 'open' and sign_in_open;
    if v_event.id is null then
        return jsonb_build_object('outcome', 'event_not_open', 'message', 'This event is not open for sign-in.');
    end if;

    select p.* into v_person
    from platform.credentials c join platform.people p on p.id = c.person_id
    where c.credential_value = v_scan and c.is_active and p.is_active
    limit 1;
    if v_person.id is null and v_scan ~ '^[0-9]{1,9}$' then
        select * into v_person from platform.people where wasra_number = v_scan::integer and is_active limit 1;
    end if;
    if v_person.id is null then
        return jsonb_build_object('outcome', 'member_not_found', 'event_id', v_event.id, 'event_date', v_event.event_date,
            'scanned_value', v_scan, 'message', 'No active member was found for this card.');
    end if;

    v_status := platform.membership_status(v_person.id, v_event.organiser_id);
    v_fal := platform.fal_display(v_person.id);
    v_name := platform.display_name(v_person.id);

    select * into v_entry from platform.entries
    where event_id = v_event.id and person_id = v_person.id and attendance_status <> 'withdrawn'
    order by id limit 1 for update;

    if v_entry.id is null then
        return jsonb_build_object(
            'outcome', 'member_not_entered', 'event_id', v_event.id, 'event_date', v_event.event_date,
            'member_id', v_person.id, 'wasra_number', v_person.wasra_number, 'competitor_name', v_name,
            'membership_status', v_status, 'firearms_authority_display', v_fal,
            'target_type', null, 'distance', null, 'shooting_class', null, 'position', null,
            'd1', null, 'd2', null, 'd3', null, 'd4', null, 'volunteer_role', null, 'volunteer_detail', null,
            'warning_code', platform.sign_in_warning(v_fal, v_status),
            'message', case
                when v_status = 'renewal_required' then 'Member found, but not entered for this event. Membership renewal required.'
                when v_status = 'not_member' then 'Member found, but not entered for this event. Membership action required.'
                else 'Member found, but not entered for this event.' end);
    end if;

    perform pg_advisory_xact_lock(hashtextextended(v_event.id::text || ':' || v_entry.id::text, 0));

    v_fal := platform.fal_display(v_person.id, v_entry.firearms_authority_snapshot);
    v_warning := platform.sign_in_warning(v_fal, v_status);

    select * into v_existing from platform.sign_ins
    where event_id = v_event.id and entry_id = v_entry.id
      and status in ('signed_in', 'attendance_only', 'late_entry', 'visitor')
    order by signed_in_at desc limit 1;

    select array[max(bay_number) filter (where detail_number = 1), max(bay_number) filter (where detail_number = 2),
                 max(bay_number) filter (where detail_number = 3), max(bay_number) filter (where detail_number = 4)],
           jsonb_object_agg(detail_number::text, bay_number)
    into v_d, v_bays
    from platform.bay_assignments where entry_id = v_entry.id;

    select string_agg(distinct role, ', ' order by role), string_agg(distinct 'D' || detail_number, ', ')
    into v_role, v_role_detail
    from platform.volunteer_assignments
    where event_id = v_event.id and (entry_id = v_entry.id or person_id = v_person.id);

    if v_existing.id is null then
        insert into platform.sign_ins (event_id, entry_id, person_id, status, scanned_value, warning_code)
        values (v_event.id, v_entry.id, v_person.id, 'signed_in', v_scan, v_warning)
        returning * into v_sign_in;
        update platform.entries set attendance_status = 'signed_in' where id = v_entry.id;
    end if;

    return jsonb_build_object(
        'outcome', case when v_existing.id is not null then 'already_signed_in'
                        when v_warning is null then 'signed_in' else 'signed_in_with_warning' end,
        'message', case when v_existing.id is not null then 'Member is already signed in.'
                        when v_warning = 'collect_fal' then 'Signed in. Collect firearms authority details.'
                        when v_warning is not null then 'Signed in with a membership warning.'
                        else 'Member signed in successfully.' end,
        'event_id', v_event.id, 'event_date', v_event.event_date, 'weekly_entry_id', v_entry.id,
        'sign_in_id', coalesce(v_sign_in.id, v_existing.id),
        'member_id', v_person.id, 'wasra_number', v_person.wasra_number, 'competitor_name', v_name,
        'signed_in_at', coalesce(v_sign_in.signed_in_at, v_existing.signed_in_at),
        'warning_code', coalesce(v_sign_in.warning_code, v_existing.warning_code),
        'firearms_authority_display', v_fal, 'membership_status', v_status,
        'target_type', v_entry.target_type, 'distance', v_entry.distance,
        'shooting_class', v_entry.shooting_class_snapshot, 'position', v_entry.position,
        'd1', v_d[1], 'd2', v_d[2], 'd3', v_d[3], 'd4', v_d[4], 'bays', v_bays,
        'volunteer_role', v_role, 'volunteer_detail', v_role_detail);
end;
$$;

create or replace function platform.scan_member_batch(p_scanned_values text[], p_event_id bigint default null)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
    v_event_id bigint := platform.pick_open_event(p_event_id);
    v_scan text;
    v_result jsonb;
    v_results jsonb := '[]'::jsonb;
    v_counts jsonb := jsonb_build_object('total', 0, 'signed_in', 0, 'signed_in_with_warning', 0, 'already_signed_in', 0,
                                         'member_not_entered', 0, 'member_not_found', 0, 'other', 0);
    v_key text;
    v_index integer := 0;
begin
    if v_event_id is null then
        return jsonb_build_object('outcome', 'event_not_open', 'message', 'No event is currently open for sign-in.', 'results', '[]'::jsonb);
    end if;
    if not platform.can_for_event(v_event_id, array['admin', 'organiser', 'sign_in']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'This account is not authorised to record sign-ins.',
                                  'summary', v_counts, 'results', '[]'::jsonb);
    end if;
    if p_scanned_values is null or coalesce(array_length(p_scanned_values, 1), 0) = 0 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'At least one scanned value is required.',
                                  'summary', v_counts, 'results', '[]'::jsonb);
    end if;
    if array_length(p_scanned_values, 1) > 250 then
        return jsonb_build_object('outcome', 'batch_too_large', 'message', 'A maximum of 250 scans may be processed in one batch.',
                                  'requested', array_length(p_scanned_values, 1), 'results', '[]'::jsonb);
    end if;

    foreach v_scan in array p_scanned_values loop
        v_index := v_index + 1;
        begin
            v_result := platform.scan_member(v_scan, v_event_id);
        exception when others then
            v_result := jsonb_build_object('outcome', 'processing_error', 'message', 'This scan could not be processed.', 'database_error', sqlstate);
        end;
        v_results := v_results || jsonb_build_array(jsonb_build_object('index', v_index, 'scanned_value', coalesce(v_scan, '')) || v_result);
        v_key := case when v_result ->> 'outcome' in ('signed_in', 'signed_in_with_warning', 'already_signed_in',
                                                      'member_not_entered', 'member_not_found')
                      then v_result ->> 'outcome' else 'other' end;
        v_counts := jsonb_set(v_counts, array[v_key], to_jsonb((v_counts ->> v_key)::integer + 1));
        v_counts := jsonb_set(v_counts, array['total'], to_jsonb((v_counts ->> 'total')::integer + 1));
    end loop;

    return jsonb_build_object('outcome', 'batch_completed', 'message', 'Batch processing completed.',
        'event_id', v_event_id, 'event_date', (select event_date from platform.events where id = v_event_id),
        'summary', v_counts, 'results', v_results);
end;
$$;

create or replace function platform.undo_sign_in(p_sign_in_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_sign_in platform.sign_ins%rowtype;
    v_event platform.events%rowtype;
    v_entry platform.entries%rowtype;
begin
    select * into v_sign_in from platform.sign_ins where id = p_sign_in_id for update;
    if v_sign_in.id is null then
        return jsonb_build_object('outcome', 'sign_in_not_found', 'sign_in_id', p_sign_in_id, 'message', 'The sign-in record could not be found.');
    end if;
    if not platform.can_for_event(v_sign_in.event_id, array['admin', 'organiser', 'sign_in']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'This account is not authorised to undo sign-ins.');
    end if;
    select * into v_event from platform.events where id = v_sign_in.event_id;
    if v_event.status <> 'open' or not v_event.sign_in_open then
        return jsonb_build_object('outcome', 'event_not_open', 'sign_in_id', p_sign_in_id, 'event_id', v_event.id,
            'event_date', v_event.event_date, 'message', 'This event is not open for sign-in changes.');
    end if;
    if v_sign_in.entry_id is null then
        return jsonb_build_object('outcome', 'not_weekly_entry_sign_in', 'sign_in_id', p_sign_in_id,
            'message', 'This record is not linked to an entry.');
    end if;
    select * into v_entry from platform.entries where id = v_sign_in.entry_id for update;
    perform pg_advisory_xact_lock(hashtextextended(v_event.id::text || ':' || v_entry.id::text, 0));

    delete from platform.sign_ins where id = v_sign_in.id;
    update platform.entries set attendance_status = 'expected' where id = v_entry.id;

    return jsonb_build_object('outcome', 'sign_in_undone', 'message', 'The sign-in was undone successfully.',
        'sign_in_id', v_sign_in.id, 'event_id', v_event.id, 'event_date', v_event.event_date,
        'weekly_entry_id', v_entry.id, 'member_id', v_sign_in.person_id,
        'wasra_number', coalesce((select wasra_number from platform.people where id = v_sign_in.person_id), v_entry.wasra_number_snapshot),
        'competitor_name', coalesce(platform.display_name(v_sign_in.person_id), v_entry.entry_name),
        'previous_status', v_sign_in.status, 'previous_signed_in_at', v_sign_in.signed_in_at,
        'attendance_status', 'expected');
end;
$$;

create or replace function platform.add_late_entry_and_sign_in(
    p_event_id bigint, p_member_id bigint, p_target_type text, p_distance text, p_shooting_class text,
    p_position text default null, p_bays jsonb default null, p_championship_score_eligible boolean default false,
    p_membership_warning_acknowledged boolean default false, p_notes text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
    v_person platform.people%rowtype;
    v_existing platform.entries%rowtype;
    v_entry platform.entries%rowtype;
    v_sign_in platform.sign_ins%rowtype;
    v_class bigint;
    v_status text;
    v_fal text;
    v_warning text;
    v_target text := upper(btrim(coalesce(p_target_type, '')));
    v_distance text := btrim(coalesce(p_distance, ''));
    v_class_text text := btrim(coalesce(p_shooting_class, ''));
    v_name text;
    k text;
    v_bay integer;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser', 'sign_in']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'This account is not authorised to add late entries.');
    end if;
    if p_event_id is null or p_member_id is null then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Event ID and member ID are required.');
    end if;
    select * into v_event from platform.events where id = p_event_id for update;
    if v_event.status <> 'open' or not v_event.sign_in_open then
        return jsonb_build_object('outcome', 'event_not_open', 'event_id', v_event.id, 'event_date', v_event.event_date,
            'message', 'The selected event is not open for sign-in.');
    end if;
    select * into v_person from platform.people where id = p_member_id and is_active;
    if v_person.id is null then
        return jsonb_build_object('outcome', 'member_not_found', 'message', 'The selected active member could not be found.');
    end if;
    v_name := platform.display_name(v_person.id);

    perform pg_advisory_xact_lock(hashtextextended(v_event.id::text || ':member:' || v_person.id::text, 0));

    select * into v_existing from platform.entries
    where event_id = v_event.id and person_id = v_person.id and attendance_status <> 'withdrawn' order by id limit 1;
    if v_existing.id is not null then
        return jsonb_build_object('outcome', 'member_already_entered', 'event_id', v_event.id, 'event_date', v_event.event_date,
            'weekly_entry_id', v_existing.id, 'member_id', v_person.id, 'wasra_number', v_person.wasra_number,
            'competitor_name', v_name, 'attendance_status', v_existing.attendance_status,
            'message', 'This member already has an entry for the selected event.');
    end if;
    if v_target not in ('E', 'P') then
        return jsonb_build_object('outcome', 'invalid_target_type', 'message', 'Target type must be E for Electronic or P for Paper.');
    end if;
    if v_distance = '' then
        return jsonb_build_object('outcome', 'invalid_distance', 'message', 'Distance is required.');
    end if;
    if v_class_text = '' then
        return jsonb_build_object('outcome', 'invalid_shooting_class', 'message', 'Shooting class is required.');
    end if;
    if p_bays is not null then
        for k, v_bay in select key, value::text::integer from jsonb_each(p_bays) where value <> 'null'::jsonb loop
            if k !~ '^[0-9]+$' or k::integer < 1 or k::integer > v_event.detail_count or v_bay < 1 or v_bay > 200 then
                return jsonb_build_object('outcome', 'invalid_bay', 'detail_number', k, 'bay_number', v_bay,
                    'message', 'A detail or bay number is outside this event.');
            end if;
        end loop;
    end if;

    v_status := platform.membership_status(v_person.id, v_event.organiser_id);
    if v_status in ('renewal_required', 'not_member') and not p_membership_warning_acknowledged then
        return jsonb_build_object('outcome', 'membership_acknowledgement_required', 'event_id', v_event.id,
            'event_date', v_event.event_date, 'member_id', v_person.id, 'wasra_number', v_person.wasra_number,
            'competitor_name', v_name, 'membership_status', v_status,
            'message', 'A membership warning must be acknowledged before adding this late entry.');
    end if;
    v_fal := platform.fal_display(v_person.id);
    v_warning := platform.sign_in_warning(v_fal, v_status);

    select cm.id into v_class from platform.class_mappings cm
    where cm.is_active and (cm.organiser_id = v_event.organiser_id or cm.organiser_id is null)
      and lower(cm.distance) = lower(v_distance)
      and (lower(cm.shooting_class) = lower(v_class_text) or lower(cm.source_shooting_class) = lower(v_class_text))
    order by (cm.organiser_id is null), case when lower(cm.shooting_class) = lower(v_class_text) then 0 else 1 end, cm.id
    limit 1;

    insert into platform.entries (event_id, organiser_id, person_id, source_ticket_number, entry_name, first_name_snapshot,
        surname_snapshot, wasra_number_snapshot, target_type, distance, class_mapping_id, shooting_class_snapshot,
        position, championship_score_eligible, entry_type, attendance_status, import_warning)
    values (v_event.id, v_event.organiser_id, v_person.id,
        'late-' || to_char(v_event.event_date, 'YYYYMMDD') || '-' || v_person.wasra_number || '-' ||
            floor(extract(epoch from clock_timestamp()) * 1000)::bigint,
        v_name, v_person.first_name, v_person.surname, v_person.wasra_number, v_target, v_distance, v_class,
        v_class_text, nullif(btrim(coalesce(p_position, '')), ''), coalesce(p_championship_score_eligible, false),
        'late_entry', 'signed_in',
        case when v_class is null then 'Late entry class was not matched to a class' end)
    returning * into v_entry;

    if p_bays is not null then
        insert into platform.bay_assignments (entry_id, detail_number, bay_number, assignment_type)
        select v_entry.id, key::smallint, value::text::smallint, 'manual'
        from jsonb_each(p_bays) where value <> 'null'::jsonb;
    end if;

    insert into platform.sign_ins (event_id, entry_id, person_id, status, scanned_value, warning_code,
                                   warning_acknowledged_at, warning_acknowledged_by, notes)
    values (v_event.id, v_entry.id, v_person.id, 'late_entry', v_person.wasra_number::text, v_warning,
            case when v_status in ('renewal_required', 'not_member') and p_membership_warning_acknowledged then now() end,
            case when v_status in ('renewal_required', 'not_member') and p_membership_warning_acknowledged then auth.uid() end,
            nullif(btrim(coalesce(p_notes, '')), ''))
    returning * into v_sign_in;

    return jsonb_build_object(
        'outcome', case when v_warning is null then 'late_entry_signed_in' else 'late_entry_signed_in_with_warning' end,
        'message', case when v_warning = 'collect_fal' then 'Late entry added and signed in. Collect firearms authority details.'
                        when v_warning is not null then 'Late entry added and signed in with a membership warning.'
                        else 'Late entry added and signed in successfully.' end,
        'event_id', v_event.id, 'event_date', v_event.event_date, 'weekly_entry_id', v_entry.id,
        'sign_in_id', v_sign_in.id, 'member_id', v_person.id, 'wasra_number', v_person.wasra_number,
        'competitor_name', v_entry.entry_name, 'entry_type', v_entry.entry_type,
        'signed_in_at', v_sign_in.signed_in_at, 'warning_code', v_warning, 'membership_status', v_status,
        'firearms_authority_display', v_fal, 'target_type', v_entry.target_type, 'distance', v_entry.distance,
        'shooting_class', v_entry.shooting_class_snapshot, 'position', v_entry.position,
        'class_mapping_matched', v_class is not null, 'bays', coalesce(p_bays, '{}'::jsonb));
end;
$$;

-- Find members by WASRA number or name (sign-in desk late entries).
create or replace function platform.search_members(p_search text, p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_q text := lower(btrim(coalesce(p_search, '')));
begin
    if not platform.is_staff() then
        return jsonb_build_object('outcome', 'not_authorised');
    end if;
    if length(v_q) < 2 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Enter at least 2 characters or a WASRA number.');
    end if;
    return jsonb_build_object('outcome', 'ok', 'members', coalesce((
        select jsonb_agg(x) from (
            select p.id as member_id, p.wasra_number, platform.display_name(p.id) as name,
                   (select o.short_name from platform.club_memberships cm join platform.organisers o on o.id = cm.organiser_id
                    where cm.person_id = p.id and cm.is_home limit 1) as home_club,
                   platform.is_current_member(p.id) as current_member
            from platform.people p
            where p.is_active
              and (p.wasra_number::text = v_q
                   or lower(p.surname) like v_q || '%'
                   or lower(concat_ws(' ', p.first_name, p.surname)) like '%' || v_q || '%'
                   or lower(concat_ws(' ', p.preferred_name, p.surname)) like '%' || v_q || '%')
            order by (p.wasra_number::text = v_q) desc, p.surname, p.first_name
            limit greatest(1, least(coalesce(p_limit, 20), 50))
        ) x), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Visitors
-- ---------------------------------------------------------------------------
create or replace function platform.check_visitor_details(p_status text, p_authority text, p_dob date, p_declaration boolean, p_bay integer)
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select case
        when p_status not in ('recorded', 'declaration', 'collect', 'not_required', 'unknown')
            then jsonb_build_object('outcome', 'invalid_authority_status', 'message', 'Invalid firearm authority status.')
        when p_status = 'recorded' and p_authority is null
            then jsonb_build_object('outcome', 'firearms_authority_required', 'message', 'Enter the firearm authority number.')
        when p_status = 'declaration' and p_dob is null
            then jsonb_build_object('outcome', 'date_of_birth_required', 'message', 'Date of birth is required when using a declaration.')
        when p_status = 'declaration' and not coalesce(p_declaration, false)
            then jsonb_build_object('outcome', 'declaration_required', 'message', 'Confirm that the visitor declaration was received.')
        when p_dob is not null and p_dob >= current_date
            then jsonb_build_object('outcome', 'invalid_date_of_birth', 'message', 'Enter a valid visitor date of birth.')
        when p_bay is not null and (p_bay < 1 or p_bay > 200)
            then jsonb_build_object('outcome', 'invalid_bay', 'bay_number', p_bay, 'message', 'The assigned bay is not valid.')
        else null
    end
$$;

create or replace function platform.create_and_sign_in_visitor(
    p_event_id bigint, p_first_name text, p_surname text, p_firearms_authority_status text,
    p_firearms_authority text default null, p_date_of_birth date default null, p_declaration_received boolean default false,
    p_host_member_id bigint default null, p_assigned_bay integer default null, p_notes text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
    v_visitor platform.visitors%rowtype;
    v_visit platform.event_visitors%rowtype;
    v_first text := btrim(coalesce(p_first_name, ''));
    v_last text := btrim(coalesce(p_surname, ''));
    v_status text := lower(btrim(coalesce(p_firearms_authority_status, '')));
    v_authority text := nullif(btrim(coalesce(p_firearms_authority, '')), '');
    v_problem jsonb;
    v_host text;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser', 'sign_in']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'This account is not authorised to sign in visitors.');
    end if;
    select * into v_event from platform.events where id = p_event_id for update;
    if v_event.status <> 'open' or not v_event.sign_in_open then
        return jsonb_build_object('outcome', 'event_not_open', 'event_id', v_event.id, 'event_date', v_event.event_date,
            'message', 'The selected event is not open for sign-in.');
    end if;
    if v_first = '' then
        return jsonb_build_object('outcome', 'invalid_first_name', 'message', 'Visitor first name is required.');
    end if;
    if v_last = '' then
        return jsonb_build_object('outcome', 'invalid_surname', 'message', 'Visitor surname is required.');
    end if;
    v_problem := platform.check_visitor_details(v_status, v_authority, p_date_of_birth, p_declaration_received, p_assigned_bay);
    if v_problem is not null then
        return v_problem;
    end if;
    if p_host_member_id is not null then
        v_host := platform.display_name(p_host_member_id);
        if v_host is null then
            return jsonb_build_object('outcome', 'host_member_not_found', 'message', 'The selected host member could not be found.');
        end if;
    end if;

    perform pg_advisory_xact_lock(hashtextextended(lower(v_first) || ':' || lower(v_last) || ':' || coalesce(p_date_of_birth::text, ''), 0));

    select * into v_visitor from platform.visitors
    where is_active and lower(first_name) = lower(v_first) and lower(surname) = lower(v_last)
      and (p_date_of_birth is null or date_of_birth = p_date_of_birth)
    order by id limit 1;
    if v_visitor.id is not null then
        return jsonb_build_object('outcome', 'possible_existing_visitor',
            'message', 'A visitor with this name already exists. Use returning visitor sign-in.',
            'visitor_id', v_visitor.id, 'temporary_number', v_visitor.temporary_number,
            'first_name', v_visitor.first_name, 'surname', v_visitor.surname,
            'firearms_authority_status', v_visitor.firearms_authority_status);
    end if;

    insert into platform.visitors (first_name, surname, date_of_birth, firearms_authority, firearms_authority_status,
                                   declaration_received, notes, first_organiser_id)
    values (v_first, v_last, p_date_of_birth, v_authority, v_status, coalesce(p_declaration_received, false),
            nullif(btrim(coalesce(p_notes, '')), ''), v_event.organiser_id)
    returning * into v_visitor;

    insert into platform.event_visitors (event_id, visitor_id, full_name, date_of_birth, firearms_authority,
        firearms_authority_status, wapol_declaration_completed, host_person_id, assigned_bay, notes)
    values (v_event.id, v_visitor.id, concat_ws(' ', v_visitor.first_name, v_visitor.surname), v_visitor.date_of_birth,
            v_visitor.firearms_authority, v_visitor.firearms_authority_status, v_visitor.declaration_received,
            p_host_member_id, p_assigned_bay, nullif(btrim(coalesce(p_notes, '')), ''))
    returning * into v_visit;

    return jsonb_build_object(
        'outcome', case when v_status in ('collect', 'unknown') then 'visitor_signed_in_with_warning' else 'visitor_signed_in' end,
        'message', case v_status
            when 'recorded' then 'Visitor created and signed in successfully.'
            when 'declaration' then 'Visitor created and signed in with declaration recorded.'
            when 'collect' then 'Visitor signed in. Collect firearm authority details.'
            when 'not_required' then 'Visitor created and signed in successfully.'
            else 'Visitor signed in with an authority-status warning.' end,
        'event_id', v_event.id, 'event_date', v_event.event_date, 'event_visitor_id', v_visit.id,
        'visitor_id', v_visitor.id, 'temporary_number', v_visitor.temporary_number,
        'first_name', v_visitor.first_name, 'surname', v_visitor.surname,
        'visitor_name', concat_ws(' ', v_visitor.first_name, v_visitor.surname),
        'firearms_authority_status', v_visitor.firearms_authority_status,
        'declaration_received', v_visitor.declaration_received, 'assigned_bay', v_visit.assigned_bay,
        'host_member_id', p_host_member_id, 'host_member_name', v_host, 'signed_in_at', v_visit.signed_in_at);
end;
$$;

create or replace function platform.sign_in_returning_visitor(
    p_event_id bigint, p_visitor_id bigint, p_firearms_authority_status text default null,
    p_firearms_authority text default null, p_date_of_birth date default null, p_declaration_received boolean default null,
    p_host_member_id bigint default null, p_assigned_bay integer default null, p_notes text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
    v_visitor platform.visitors%rowtype;
    v_existing platform.event_visitors%rowtype;
    v_visit platform.event_visitors%rowtype;
    v_status text;
    v_authority text;
    v_dob date;
    v_decl boolean;
    v_problem jsonb;
    v_host text;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser', 'sign_in']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'This account is not authorised to sign in visitors.');
    end if;
    select * into v_event from platform.events where id = p_event_id for update;
    if v_event.status <> 'open' or not v_event.sign_in_open then
        return jsonb_build_object('outcome', 'event_not_open', 'event_id', v_event.id, 'event_date', v_event.event_date,
            'message', 'The selected event is not open for sign-in.');
    end if;
    select * into v_visitor from platform.visitors where id = p_visitor_id and is_active for update;
    if v_visitor.id is null then
        return jsonb_build_object('outcome', 'visitor_not_found', 'message', 'The selected active visitor could not be found.');
    end if;

    perform pg_advisory_xact_lock(hashtextextended(v_event.id::text || ':visitor:' || v_visitor.id::text, 0));

    select * into v_existing from platform.event_visitors where event_id = v_event.id and visitor_id = v_visitor.id;
    if v_existing.id is not null then
        return jsonb_build_object('outcome', 'visitor_already_signed_in',
            'message', 'This visitor is already signed in to the selected event.',
            'event_id', v_event.id, 'event_date', v_event.event_date, 'event_visitor_id', v_existing.id,
            'visitor_id', v_visitor.id, 'temporary_number', v_visitor.temporary_number,
            'visitor_name', concat_ws(' ', v_visitor.first_name, v_visitor.surname),
            'firearms_authority_status', v_existing.firearms_authority_status,
            'assigned_bay', v_existing.assigned_bay, 'signed_in_at', v_existing.signed_in_at);
    end if;

    v_status := lower(btrim(coalesce(nullif(p_firearms_authority_status, ''), v_visitor.firearms_authority_status)));
    v_authority := coalesce(nullif(btrim(coalesce(p_firearms_authority, '')), ''), nullif(btrim(coalesce(v_visitor.firearms_authority, '')), ''));
    v_dob := coalesce(p_date_of_birth, v_visitor.date_of_birth);
    v_decl := coalesce(p_declaration_received, v_visitor.declaration_received, false);
    v_problem := platform.check_visitor_details(v_status, v_authority, v_dob, v_decl, p_assigned_bay);
    if v_problem is not null then
        return v_problem;
    end if;
    if p_host_member_id is not null then
        v_host := platform.display_name(p_host_member_id);
        if v_host is null then
            return jsonb_build_object('outcome', 'host_member_not_found', 'message', 'The selected host member could not be found.');
        end if;
    end if;

    update platform.visitors
    set firearms_authority_status = v_status,
        firearms_authority = case when v_status = 'recorded' then v_authority end,
        date_of_birth = case when v_status = 'declaration' then v_dob else date_of_birth end,
        declaration_received = case when v_status = 'declaration' then v_decl else false end,
        notes = coalesce(nullif(btrim(coalesce(p_notes, '')), ''), notes)
    where id = v_visitor.id returning * into v_visitor;

    insert into platform.event_visitors (event_id, visitor_id, full_name, date_of_birth, firearms_authority,
        firearms_authority_status, wapol_declaration_completed, host_person_id, assigned_bay, notes)
    values (v_event.id, v_visitor.id, concat_ws(' ', v_visitor.first_name, v_visitor.surname),
            case when v_status = 'declaration' then v_dob end,
            case when v_status = 'recorded' then v_authority end,
            v_status, case when v_status = 'declaration' then v_decl else false end,
            p_host_member_id, p_assigned_bay, nullif(btrim(coalesce(p_notes, '')), ''))
    returning * into v_visit;

    return jsonb_build_object(
        'outcome', case when v_status in ('collect', 'unknown') then 'returning_visitor_signed_in_with_warning'
                        else 'returning_visitor_signed_in' end,
        'message', case v_status
            when 'recorded' then 'Returning visitor signed in successfully.'
            when 'declaration' then 'Returning visitor signed in with declaration recorded.'
            when 'collect' then 'Returning visitor signed in. Collect firearm authority details.'
            when 'not_required' then 'Returning visitor signed in successfully.'
            else 'Returning visitor signed in with an authority-status warning.' end,
        'event_id', v_event.id, 'event_date', v_event.event_date, 'event_visitor_id', v_visit.id,
        'visitor_id', v_visitor.id, 'temporary_number', v_visitor.temporary_number,
        'first_name', v_visitor.first_name, 'surname', v_visitor.surname,
        'visitor_name', concat_ws(' ', v_visitor.first_name, v_visitor.surname),
        'firearms_authority_status', v_status,
        'declaration_received', case when v_status = 'declaration' then v_decl else false end,
        'assigned_bay', v_visit.assigned_bay, 'host_member_id', p_host_member_id, 'host_member_name', v_host,
        'signed_in_at', v_visit.signed_in_at);
end;
$$;

create or replace function platform.search_returning_visitors(p_search_text text, p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_q text := lower(btrim(coalesce(p_search_text, '')));
begin
    if not exists (select 1 from platform.my_roles() r where r.role in ('admin', 'organiser', 'sign_in'))
       and not platform.is_association_admin() then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'This account is not authorised to search visitors.');
    end if;
    if length(v_q) < 2 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Enter at least 2 characters or a visitor number.');
    end if;
    return jsonb_build_object('outcome', 'ok', 'visitors', coalesce((
        select jsonb_agg(x) from (
            select v.id as visitor_id, v.temporary_number, v.first_name, v.surname, v.firearms_authority_status,
                   v.declaration_received, max(e.event_date) as last_visit_date, count(ev.id) as visit_count
            from platform.visitors v
            left join platform.event_visitors ev on ev.visitor_id = v.id
            left join platform.events e on e.id = ev.event_id
            where v.is_active
              and (lower(v.temporary_number) = v_q or lower(v.first_name) like '%' || v_q || '%'
                   or lower(v.surname) like '%' || v_q || '%'
                   or lower(concat_ws(' ', v.first_name, v.surname)) like '%' || v_q || '%')
            group by v.id
            order by (lower(v.temporary_number) = v_q) desc, max(e.event_date) desc nulls last, v.surname, v.first_name
            limit greatest(1, least(coalesce(p_limit, 20), 50))
        ) x), '[]'::jsonb));
end;
$$;

create or replace function platform.undo_visitor_sign_in(p_event_visitor_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_visit platform.event_visitors%rowtype;
    v_event platform.events%rowtype;
    v_visitor platform.visitors%rowtype;
begin
    select * into v_visit from platform.event_visitors where id = p_event_visitor_id for update;
    if v_visit.id is null then
        return jsonb_build_object('outcome', 'visitor_sign_in_not_found', 'event_visitor_id', p_event_visitor_id,
            'message', 'The visitor sign-in record could not be found.');
    end if;
    if not platform.can_for_event(v_visit.event_id, array['admin', 'organiser', 'sign_in']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'This account is not authorised to undo visitor sign-ins.');
    end if;
    select * into v_event from platform.events where id = v_visit.event_id;
    if v_event.status <> 'open' or not v_event.sign_in_open then
        return jsonb_build_object('outcome', 'event_not_open', 'event_visitor_id', v_visit.id, 'event_id', v_event.id,
            'event_date', v_event.event_date, 'message', 'This event is not open for visitor sign-in changes.');
    end if;
    select * into v_visitor from platform.visitors where id = v_visit.visitor_id;
    delete from platform.event_visitors where id = v_visit.id;
    return jsonb_build_object('outcome', 'visitor_sign_in_undone',
        'message', 'The visitor sign-in was undone. The visitor profile was retained.',
        'event_visitor_id', v_visit.id, 'event_id', v_event.id, 'event_date', v_event.event_date,
        'visitor_id', v_visitor.id, 'temporary_number', v_visitor.temporary_number,
        'visitor_name', concat_ws(' ', v_visitor.first_name, v_visitor.surname),
        'previous_signed_in_at', v_visit.signed_in_at, 'previous_assigned_bay', v_visit.assigned_bay,
        'visitor_profile_retained', true);
end;
$$;

-- Visitors signed in to an event (sign-in desk list).
create or replace function platform.event_visitor_list(p_event_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when not platform.can_for_event(p_event_id, array['admin', 'organiser', 'sign_in', 'read_only'])
        then jsonb_build_object('outcome', 'not_authorised')
        else jsonb_build_object('outcome', 'ok', 'visitors', coalesce((
            select jsonb_agg(jsonb_build_object(
                'event_visitor_id', ev.id, 'visitor_id', v.id, 'temporary_number', v.temporary_number,
                'visitor_name', ev.full_name, 'firearms_authority_status', ev.firearms_authority_status,
                'assigned_bay', ev.assigned_bay, 'host_member_name', platform.display_name(ev.host_person_id),
                'signed_in_at', ev.signed_in_at) order by ev.signed_in_at)
            from platform.event_visitors ev join platform.visitors v on v.id = ev.visitor_id
            where ev.event_id = p_event_id), '[]'::jsonb))
    end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
do $do$
declare
    f text;
begin
    foreach f in array array[
        'platform.display_name(bigint)', 'platform.membership_status(bigint, bigint)',
        'platform.fal_display(bigint, text)', 'platform.sign_in_warning(text, text)', 'platform.pick_open_event(bigint)',
        'platform.create_calendar_event(bigint, date, text, text, time, time, text, text, bigint, integer, boolean)',
        'platform.set_event_sign_in_state(bigint, boolean)', 'platform.set_active_event(bigint)',
        'platform.set_entries_open(bigint, boolean)', 'platform.list_recent_events(bigint, integer)',
        'platform.event_roster(bigint)', 'platform.scan_member(text, bigint)', 'platform.scan_member_batch(text[], bigint)',
        'platform.undo_sign_in(bigint)',
        'platform.add_late_entry_and_sign_in(bigint, bigint, text, text, text, text, jsonb, boolean, boolean, text)',
        'platform.search_members(text, integer)',
        'platform.check_visitor_details(text, text, date, boolean, integer)',
        'platform.create_and_sign_in_visitor(bigint, text, text, text, text, date, boolean, bigint, integer, text)',
        'platform.sign_in_returning_visitor(bigint, bigint, text, text, date, boolean, bigint, integer, text)',
        'platform.search_returning_visitors(text, integer)', 'platform.undo_visitor_sign_in(bigint)',
        'platform.event_visitor_list(bigint)']
    loop
        execute format('revoke all on function %s from public, anon', f);
        execute format('grant execute on function %s to authenticated, service_role', f);
    end loop;
end
$do$;

commit;
