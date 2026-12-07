-- WASRA platform – 008: entries, allocation import, start lists and WEIDs
--
-- The WASPS entry functions for many organisers:
--   public (no login): list_open_events, entry_options, submit_entry
--   members:           submit_member_entry, my_entries, cancel_my_entry
--   staff:             list_event_entries, delete_event_entry, import_event (allocation result),
--                      event_start_list, next_weid, export_weids, list_class_mappings
--
-- Run after 007. Safe to run more than once.

begin;

-- The public entry form calls three checked functions without a login.
grant usage on schema platform to anon;

-- Classes offered for an organiser: its own list, or the shared one if it has none.
create or replace function platform.event_classes(p_organiser_id bigint)
returns setof platform.class_mappings
language sql
stable
security definer
set search_path = ''
as $$
    select cm.* from platform.class_mappings cm
    where cm.is_active
      and (cm.organiser_id = p_organiser_id
           or (cm.organiser_id is null
               and not exists (select 1 from platform.class_mappings x where x.organiser_id = p_organiser_id and x.is_active)))
$$;

create or replace function platform.volunteer_roles(p_organiser_id bigint)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        (select array_agg(r) from platform.organiser_settings s, jsonb_array_elements_text(s.settings -> 'volunteer_roles') r
         where s.organiser_id = p_organiser_id),
        array['Range Officer', 'Trainee Range Officer', 'Visitor Assistant'])
$$;

-- ---------------------------------------------------------------------------
-- Public entry form
-- ---------------------------------------------------------------------------
create or replace function platform.list_open_events(p_organiser_code text default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object(
               'id', e.id, 'event_date', e.event_date, 'name', e.name,
               'start_time', e.start_time, 'end_time', e.end_time,
               'organiser_code', o.code, 'organiser_name', coalesce(o.short_name, o.name),
               'venue', v.name) order by e.event_date, e.id), '[]'::jsonb)
    from platform.events e
    join platform.organisers o on o.id = e.organiser_id and o.is_active
    left join platform.venues v on v.id = e.venue_id
    where e.entries_open
      and e.event_date >= (now() at time zone 'Australia/Perth')::date
      and e.calendar_status not in ('cancelled', 'finalised')
      and e.status not in ('finalised', 'archived')
      and (p_organiser_code is null or o.code = upper(p_organiser_code))
$$;

create or replace function platform.entry_options(p_event_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'classes', coalesce((
            select jsonb_agg(jsonb_build_object('source_shooting_class', c.source_shooting_class, 'distance', c.distance)
                             order by c.distance, c.id)
            from platform.event_classes(e.organiser_id) c), '[]'::jsonb),
        'volunteer_roles', to_jsonb(platform.volunteer_roles(e.organiser_id)))
    from platform.events e
    where e.id = p_event_id and e.entries_open
$$;

create or replace function platform.submit_entry(
    p_event_id bigint, p_is_visitor boolean, p_wasra text, p_first_name text, p_surname text,
    p_target_type text, p_distance text, p_shooting_class text, p_position text,
    p_volunteer_role text default null, p_sharing_with text default null, p_website text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
    v_person platform.people%rowtype;
    v_first text := regexp_replace(btrim(coalesce(p_first_name, '')), '\s+', ' ', 'g');
    v_last text := regexp_replace(btrim(coalesce(p_surname, '')), '\s+', ' ', 'g');
    v_wasra integer;
    v_class text;
    v_distance text;
    v_position text;
    v_role text := nullif(btrim(coalesce(p_volunteer_role, '')), '');
    v_sharing text := nullif(left(regexp_replace(btrim(coalesce(p_sharing_with, '')), '\s+', ' ', 'g'), 120), '');
    v_id bigint;
begin
    -- Honeypot: look successful to a bot, save nothing.
    if nullif(btrim(coalesce(p_website, '')), '') is not null then
        return jsonb_build_object('outcome', 'entry_received', 'message', 'Entry received.');
    end if;

    select * into v_event from platform.events where id = p_event_id;
    if v_event.id is null or not v_event.entries_open
       or v_event.event_date < (now() at time zone 'Australia/Perth')::date
       or v_event.calendar_status in ('cancelled', 'finalised') or v_event.status in ('finalised', 'archived') then
        return jsonb_build_object('outcome', 'entries_closed', 'message', 'Entries are not open for that event.');
    end if;

    if (select count(*) from platform.entry_submissions where submitted_at > now() - interval '1 minute') >= 30 then
        return jsonb_build_object('outcome', 'too_busy', 'message', 'Too many entries at once. Please wait a minute and try again.');
    end if;
    if (select count(*) from platform.entry_submissions where event_id = p_event_id) >= 250 then
        return jsonb_build_object('outcome', 'entries_full', 'message', 'This event is full. Please contact an organiser.');
    end if;

    if p_target_type not in ('Electronic', 'Paper') then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Choose Electronic or Paper.');
    end if;

    select c.source_shooting_class, c.distance into v_class, v_distance
    from platform.event_classes(v_event.organiser_id) c
    where c.source_shooting_class = p_shooting_class and lower(c.distance) = lower(coalesce(p_distance, ''))
    order by c.id limit 1;
    if v_class is null then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Choose a class and distance from the list.');
    end if;

    if lower(v_class) like '%benchrest%' then
        v_position := 'Benchrest';
    elsif p_position in ('Prone', 'Other position') then
        v_position := p_position;
    else
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Choose your shooting position.');
    end if;

    if v_role is not null and not (v_role = any (platform.volunteer_roles(v_event.organiser_id))) then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Choose a volunteer role from the list.');
    end if;

    if coalesce(p_is_visitor, false) then
        if v_first = '' or v_last = '' then
            return jsonb_build_object('outcome', 'invalid_request', 'message', 'First name and surname are required.');
        end if;
        if v_first !~ '^[A-Za-zÀ-ɏ][A-Za-zÀ-ɏ ''.-]{0,59}$'
           or v_last !~ '^[A-Za-zÀ-ɏ][A-Za-zÀ-ɏ ''.-]{0,59}$' then
            return jsonb_build_object('outcome', 'invalid_request',
                'message', 'Names can only use letters, spaces, hyphens, apostrophes and full stops.');
        end if;
    else
        if coalesce(p_wasra, '') !~ '^\s*[0-9]{1,6}\s*$' then
            return jsonb_build_object('outcome', 'invalid_request', 'message', 'Enter your WASRA number using digits only.');
        end if;
        v_wasra := btrim(p_wasra)::integer;
        if v_last = '' then
            return jsonb_build_object('outcome', 'invalid_request', 'message', 'Surname is required.');
        end if;
        select * into v_person from platform.people p
        where p.wasra_number = v_wasra and p.is_active
          and regexp_replace(lower(p.surname), '[^a-z]', '', 'g') = regexp_replace(lower(v_last), '[^a-z]', '', 'g')
        limit 1;
        if v_person.id is null then
            return jsonb_build_object('outcome', 'member_not_found',
                'message', 'We could not match that WASRA number and surname to a current member. Check your membership card, or choose Visitor.');
        end if;
        v_first := v_person.first_name;
        v_last := v_person.surname;
    end if;

    begin
        insert into platform.entry_submissions (event_id, person_id, wasra_number, is_visitor, first_name, surname,
            target_type, distance, shooting_class, position, volunteer_role, sharing_with)
        values (p_event_id, v_person.id, v_wasra, coalesce(p_is_visitor, false), v_first, v_last,
            p_target_type, v_distance, v_class, v_position, v_role, v_sharing)
        returning id into v_id;
    exception when unique_violation then
        return jsonb_build_object('outcome', 'already_entered',
            'message', 'You are already entered in this event. Contact an organiser if something needs changing.');
    end;

    return jsonb_build_object('outcome', 'entry_received', 'entry_id', v_id, 'name', v_first || ' ' || v_last,
        'event_date', v_event.event_date, 'message', 'Entry received.');
end;
$$;

-- ---------------------------------------------------------------------------
-- Members (logged in)
-- ---------------------------------------------------------------------------
create or replace function platform.submit_member_entry(
    p_event_id bigint, p_target_type text, p_distance text, p_shooting_class text, p_position text,
    p_volunteer_role text default null, p_sharing_with text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_person platform.people%rowtype;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in', 'message', 'Please sign in first.');
    end if;
    select p.* into v_person from platform.member_accounts ma join platform.people p on p.id = ma.person_id
    where ma.user_id = auth.uid();
    if v_person.id is null then
        return jsonb_build_object('outcome', 'not_linked', 'message', 'Link your membership first.');
    end if;
    if not v_person.is_active then
        return jsonb_build_object('outcome', 'member_not_found', 'message', 'Your membership is not current. Contact an organiser.');
    end if;
    return platform.submit_entry(p_event_id, false, v_person.wasra_number::text, '', v_person.surname,
        p_target_type, p_distance, p_shooting_class, p_position, p_volunteer_role, p_sharing_with, null);
end;
$$;

create or replace function platform.my_entries()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when auth.uid() is null then jsonb_build_object('outcome', 'not_signed_in')
    else jsonb_build_object('outcome', 'ok', 'entries', coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', s.id, 'event_id', e.id, 'event_date', e.event_date, 'event_name', e.name,
            'organiser_code', o.code, 'shooting_class', s.shooting_class, 'position', s.position,
            'distance', s.distance, 'target_type', s.target_type, 'entries_open', e.entries_open)
            order by e.event_date)
        from platform.entry_submissions s
        join platform.events e on e.id = s.event_id
        join platform.organisers o on o.id = e.organiser_id
        where s.person_id = platform.my_person_id()
          and e.event_date >= (now() at time zone 'Australia/Perth')::date), '[]'::jsonb))
    end
$$;

create or replace function platform.cancel_my_entry(p_entry_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_found bigint;
    v_open boolean;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in', 'message', 'Please sign in first.');
    end if;
    select s.id, e.entries_open into v_found, v_open
    from platform.entry_submissions s join platform.events e on e.id = s.event_id
    where s.id = p_entry_id and s.person_id = platform.my_person_id();
    if v_found is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Entry not found.');
    end if;
    if not v_open then
        return jsonb_build_object('outcome', 'closed', 'message', 'Entries for that event are closed. Contact an organiser to change it.');
    end if;
    delete from platform.entry_submissions where id = v_found;
    return jsonb_build_object('outcome', 'ok');
end;
$$;

-- ---------------------------------------------------------------------------
-- Staff: entries received, allocation import, start lists
-- ---------------------------------------------------------------------------
create or replace function platform.list_event_entries(p_event_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when not platform.can_for_event(p_event_id, array['admin', 'organiser'])
        then jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may do this.')
    else jsonb_build_object('outcome', 'ok',
        'event_date', (select event_date from platform.events where id = p_event_id),
        'detail_count', (select detail_count from platform.events where id = p_event_id),
        'entries', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', s.id, 'submitted_at', s.submitted_at, 'is_visitor', s.is_visitor,
                'wasra_number', s.wasra_number,
                -- Visitors get a stable temporary number (6 digits from 900000) for the allocation.
                'effective_number', coalesce(s.wasra_number, 900000 + s.id),
                'first_name', s.first_name, 'surname', s.surname, 'target_type', s.target_type,
                'distance', s.distance, 'shooting_class', s.shooting_class, 'position', s.position,
                'volunteer_role', s.volunteer_role, 'sharing_with', s.sharing_with,
                'bay_lock', (select bl.bay_number from platform.bay_locks bl
                             join platform.events e on e.id = s.event_id
                             where bl.person_id = s.person_id and bl.is_active
                               and (bl.organiser_id is null or bl.organiser_id = e.organiser_id)
                               and (bl.venue_id is null or bl.venue_id = e.venue_id)
                             order by bl.organiser_id nulls last limit 1),
                'can_be_official', coalesce((select p.can_be_official from platform.people p where p.id = s.person_id), true))
                order by s.id)
            from platform.entry_submissions s where s.event_id = p_event_id), '[]'::jsonb))
    end
$$;

create or replace function platform.delete_event_entry(p_entry_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event bigint;
begin
    select event_id into v_event from platform.entry_submissions where id = p_entry_id;
    if v_event is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Entry not found.');
    end if;
    if not platform.can_for_event(v_event, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may do this.');
    end if;
    delete from platform.entry_submissions where id = p_entry_id;
    return jsonb_build_object('outcome', 'ok');
end;
$$;

-- The allocation result for an event: entries with bays per detail, and volunteers.
-- Entry fields: wasra_number (900000+ for visitors), first_name, surname, target_type (E/P), distance,
-- fkcid, mcid, shooting_class, position, championship_score_eligible, volunteer_preference,
-- sharing_with, weid, source_ticket_number, source_booking_id, and bays as {"1": 5, "2": 6, ...}
-- (or d1..d4). Volunteer fields: detail_number, role, wasra_number or member_name.
create or replace function platform.import_event(p_event_id bigint, p_entries jsonb, p_volunteers jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
    r jsonb;
    v jsonb;
    v_wasra integer;
    v_person bigint;
    v_class bigint;
    v_entry bigint;
    v_ticket text;
    v_bays jsonb;
    k text;
    v_bay integer;
    v_vol_person bigint;
    v_vol_entry bigint;
    v_name text;
    c_entries integer := 0;
    c_bays integer := 0;
    c_vols integer := 0;
    c_unmatched integer := 0;
    c_dupes integer := 0;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may import an event.');
    end if;
    if p_entries is null or jsonb_typeof(p_entries) <> 'array' or jsonb_array_length(p_entries) = 0 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'At least one event entry is required.');
    end if;
    if jsonb_array_length(p_entries) > 500 then
        return jsonb_build_object('outcome', 'import_too_large', 'message', 'A maximum of 500 entries may be imported.');
    end if;

    select * into v_event from platform.events where id = p_event_id for update;
    if v_event.id is null then
        return jsonb_build_object('outcome', 'event_not_found', 'message', 'The selected event could not be found.');
    end if;
    if exists (select 1 from platform.sign_ins where event_id = v_event.id) then
        return jsonb_build_object('outcome', 'event_has_sign_ins', 'event_id', v_event.id,
            'sign_in_count', (select count(*) from platform.sign_ins where event_id = v_event.id),
            'message', 'This event already has sign-ins and cannot be replaced.');
    end if;
    if v_event.status in ('finalised', 'archived') then
        return jsonb_build_object('outcome', 'event_locked', 'message', 'A finalised or archived event cannot be replaced.');
    end if;

    delete from platform.volunteer_assignments where event_id = v_event.id;
    delete from platform.entries where event_id = v_event.id;

    for r in select value from jsonb_array_elements(p_entries) loop
        v_wasra := case when (r ->> 'wasra_number') ~ '^[0-9]{1,9}$' then (r ->> 'wasra_number')::integer end;
        if v_wasra is null or v_wasra <= 0 then
            raise exception 'Invalid WASRA number in import row: %', r;
        end if;
        v_ticket := coalesce(nullif(r ->> 'source_ticket_number', ''),
            'event-' || to_char(v_event.event_date, 'YYYYMMDD') || '-' || coalesce(nullif(r ->> 'weid', ''), v_wasra::text));
        if exists (select 1 from platform.entries where event_id = v_event.id and source_ticket_number = v_ticket) then
            c_dupes := c_dupes + 1;
            continue;
        end if;

        v_person := case when v_wasra < 900000 then (select id from platform.people where wasra_number = v_wasra and is_active) end;
        if v_person is null and v_wasra < 900000 then
            c_unmatched := c_unmatched + 1;
        end if;

        select c.id into v_class from platform.event_classes(v_event.organiser_id) c
        where lower(c.distance) = lower(coalesce(r ->> 'distance', ''))
          and ((c.fkcid = nullif(r ->> 'fkcid', '')::integer and c.mcid = nullif(r ->> 'mcid', '')::integer)
               or c.source_shooting_class = r ->> 'shooting_class' or c.shooting_class = r ->> 'shooting_class')
        order by (c.fkcid = nullif(r ->> 'fkcid', '')::integer) desc nulls last, c.id
        limit 1;

        insert into platform.entries (event_id, organiser_id, person_id, source_booking_id, source_ticket_number,
            entry_name, first_name_snapshot, surname_snapshot, wasra_number_snapshot, target_type, distance,
            class_mapping_id, shooting_class_snapshot, position, championship_score_eligible, entry_type,
            volunteer_preference, sharing_with_text, attendance_status, import_warning, weid)
        values (v_event.id, v_event.organiser_id, v_person, nullif(r ->> 'source_booking_id', ''), v_ticket,
            btrim(concat_ws(' ', r ->> 'first_name', r ->> 'surname')),
            nullif(r ->> 'first_name', ''), nullif(r ->> 'surname', ''), v_wasra,
            case when upper(r ->> 'target_type') like 'E%' then 'E' else 'P' end,
            coalesce(r ->> 'distance', ''), v_class, nullif(r ->> 'shooting_class', ''), nullif(r ->> 'position', ''),
            coalesce((r ->> 'championship_score_eligible')::boolean, false),
            case when v_wasra >= 900000 then 'visitor' when v_event.is_test then 'historical' else 'booking' end,
            nullif(r ->> 'volunteer_preference', ''), nullif(r ->> 'sharing_with', ''), 'expected',
            case when v_person is null and v_wasra < 900000 then 'Member not matched by WASRA number' end,
            case when (r ->> 'weid') ~ '^[0-9]{1,9}$' then (r ->> 'weid')::integer end)
        returning id into v_entry;
        c_entries := c_entries + 1;

        v_bays := coalesce(r -> 'bays', jsonb_strip_nulls(jsonb_build_object('1', r -> 'd1', '2', r -> 'd2', '3', r -> 'd3', '4', r -> 'd4')));
        for k, v_bay in select key, nullif(value #>> '{}', '')::integer from jsonb_each(v_bays) where value <> 'null'::jsonb loop
            if v_bay is not null then
                insert into platform.bay_assignments (entry_id, detail_number, bay_number, assignment_type)
                values (v_entry, k::smallint, v_bay, 'manual');
                c_bays := c_bays + 1;
            end if;
        end loop;
    end loop;

    if p_volunteers is not null and jsonb_typeof(p_volunteers) = 'array' then
        for v in select value from jsonb_array_elements(p_volunteers) loop
            v_name := btrim(coalesce(v ->> 'member_name', ''));
            v_vol_person := null;
            if (v ->> 'wasra_number') ~ '^[0-9]{1,9}$' then
                select id into v_vol_person from platform.people where wasra_number = (v ->> 'wasra_number')::integer;
            elsif v_name <> '' then
                select p.id into v_vol_person from platform.people p
                left join platform.entries en on en.event_id = v_event.id and en.person_id = p.id
                where lower(regexp_replace(concat_ws(' ', p.first_name, p.surname), '\s+', ' ', 'g')) = lower(regexp_replace(v_name, '\s+', ' ', 'g'))
                   or lower(regexp_replace(concat_ws(' ', coalesce(p.preferred_name, p.first_name), p.surname), '\s+', ' ', 'g')) = lower(regexp_replace(v_name, '\s+', ' ', 'g'))
                order by en.id nulls last limit 1;
            else
                continue;
            end if;
            if v_vol_person is null then
                raise exception 'Volunteer could not be matched: %', coalesce(nullif(v_name, ''), v ->> 'wasra_number');
            end if;
            select id into v_vol_entry from platform.entries where event_id = v_event.id and person_id = v_vol_person limit 1;
            insert into platform.volunteer_assignments (event_id, detail_number, role, person_id, entry_id)
            values (v_event.id, (v ->> 'detail_number')::smallint, v ->> 'role', v_vol_person, v_vol_entry);
            c_vols := c_vols + 1;
        end loop;
    end if;

    return jsonb_build_object('outcome', 'event_imported', 'message', 'Event assignments imported successfully.',
        'event_id', v_event.id, 'event_date', v_event.event_date, 'entries_imported', c_entries,
        'bay_assignments_imported', c_bays, 'volunteers_imported', c_vols, 'members_unmatched', c_unmatched,
        'duplicate_entries_skipped', c_dupes, 'is_test', v_event.is_test);
end;
$$;

-- WEIDs are Meyton start numbers, unique within an organiser.
create or replace function platform.assign_weids(p_organiser_id bigint, p_event_ids bigint[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_next integer;
    v_new jsonb := '[]'::jsonb;
    r record;
begin
    perform pg_advisory_xact_lock(hashtextextended('weid:' || p_organiser_id, 0));
    select coalesce(max(weid), 0) + 1 into v_next from platform.entries where organiser_id = p_organiser_id;
    for r in select en.id from platform.entries en join platform.events e on e.id = en.event_id
             where en.event_id = any (p_event_ids) and en.weid is null order by e.event_date, en.id loop
        update platform.entries set weid = v_next where id = r.id;
        v_new := v_new || to_jsonb(v_next);
        v_next := v_next + 1;
    end loop;
    return v_new;
end;
$$;

create or replace function platform.start_list_rows(p_event_ids bigint[])
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(x order by x.event_date, x.weid), '[]'::jsonb)
    from (
        select en.weid, e.event_date, en.first_name_snapshot as first_name, en.surname_snapshot as surname,
               en.entry_name, en.wasra_number_snapshot as wasra, en.target_type, en.distance,
               case when en.championship_score_eligible then 'Y' else 'N' end as cscore,
               en.entry_type, en.source_ticket_number as booking_id, cm.fkcid, cm.mcid, cm.mcid as fkmcid,
               (select jsonb_object_agg(ba.detail_number::text, ba.bay_number) from platform.bay_assignments ba where ba.entry_id = en.id) as bays,
               (select ba.bay_number from platform.bay_assignments ba where ba.entry_id = en.id and ba.detail_number = 1) as d1,
               (select ba.bay_number from platform.bay_assignments ba where ba.entry_id = en.id and ba.detail_number = 2) as d2,
               (select ba.bay_number from platform.bay_assignments ba where ba.entry_id = en.id and ba.detail_number = 3) as d3,
               (select ba.bay_number from platform.bay_assignments ba where ba.entry_id = en.id and ba.detail_number = 4) as d4
        from platform.entries en
        join platform.events e on e.id = en.event_id
        left join platform.class_mappings cm on cm.id = en.class_mapping_id
        where en.event_id = any (p_event_ids) and en.weid is not null
    ) x
$$;

create or replace function platform.event_start_list(p_event_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
    v_new jsonb;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may build start lists.');
    end if;
    select * into v_event from platform.events where id = p_event_id;
    if v_event.id is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;
    v_new := platform.assign_weids(v_event.organiser_id, array[v_event.id]);
    return jsonb_build_object('outcome', 'ok', 'event_date', v_event.event_date, 'new_weids', v_new,
        'rows', platform.start_list_rows(array[v_event.id]));
end;
$$;

create or replace function platform.next_weid(p_event_id bigint)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_org bigint := platform.event_organiser(p_event_id);
    v_max integer;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may look up the next WEID.');
    end if;
    select max(weid) into v_max from platform.entries where organiser_id = v_org and event_id <> p_event_id;
    return jsonb_build_object('outcome', 'ok', 'max_weid', v_max,
        'next_weid', case when v_max is null then null else v_max + 1 end,
        'event_first_weid', (select min(weid) from platform.entries where event_id = p_event_id));
end;
$$;

create or replace function platform.export_weids(p_organiser_id bigint, p_from date, p_to date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_events bigint[];
begin
    if not (platform.is_association_admin() or platform.has_role(p_organiser_id, array['admin', 'organiser'])) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may export WEIDs.');
    end if;
    select coalesce(array_agg(id), '{}') into v_events from platform.events
    where organiser_id = p_organiser_id and event_date between p_from and p_to;
    perform platform.assign_weids(p_organiser_id, v_events);
    return jsonb_build_object('outcome', 'ok', 'rows', platform.start_list_rows(v_events));
end;
$$;

create or replace function platform.list_class_mappings(p_organiser_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when not (platform.is_association_admin() or platform.has_role(p_organiser_id, array['admin', 'organiser']))
        then jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may read class mappings.')
    else jsonb_build_object('outcome', 'ok', 'mappings', coalesce((
        select jsonb_agg(jsonb_build_object('id', c.id, 'source_shooting_class', c.source_shooting_class,
            'shooting_class', c.shooting_class, 'distance', c.distance, 'fkcid', c.fkcid, 'mcid', c.mcid,
            'is_active', c.is_active) order by c.id)
        from platform.event_classes(p_organiser_id) c), '[]'::jsonb))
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
        'platform.event_classes(bigint)', 'platform.volunteer_roles(bigint)',
        'platform.submit_member_entry(bigint, text, text, text, text, text, text)', 'platform.my_entries()',
        'platform.cancel_my_entry(bigint)', 'platform.list_event_entries(bigint)', 'platform.delete_event_entry(bigint)',
        'platform.import_event(bigint, jsonb, jsonb)', 'platform.assign_weids(bigint, bigint[])',
        'platform.start_list_rows(bigint[])', 'platform.event_start_list(bigint)', 'platform.next_weid(bigint)',
        'platform.export_weids(bigint, date, date)', 'platform.list_class_mappings(bigint)']
    loop
        execute format('revoke all on function %s from public, anon', f);
        execute format('grant execute on function %s to authenticated, service_role', f);
    end loop;
    -- The public entry form.
    foreach f in array array[
        'platform.list_open_events(text)', 'platform.entry_options(bigint)',
        'platform.submit_entry(bigint, boolean, text, text, text, text, text, text, text, text, text, text)']
    loop
        execute format('revoke all on function %s from public', f);
        execute format('grant execute on function %s to anon, authenticated, service_role', f);
    end loop;
end
$do$;

-- assign_weids and start_list_rows are only used inside the checked functions above.
revoke execute on function platform.assign_weids(bigint, bigint[]), platform.start_list_rows(bigint[]) from authenticated;

commit;
