-- WASPS Supabase structure (no data), exported 7 December 2026 for reference.
-- NOT a migration: do not run. Hard-coded member numbers have been removed.

-- view: app_sign_in_roster
create or replace view public.app_sign_in_roster as  SELECT weekly_entry_id,
    event_id,
    event_date,
    wasra_number,
    competitor_name,
    firearms_authority_display,
    target_type,
    distance,
    shooting_class,
    "position",
    d1,
    d2,
    d3,
    d4,
    volunteer_role,
    volunteer_detail,
    attendance_status,
    signed_in_at,
    warning_code
   FROM ( SELECT we.id AS weekly_entry_id,
            e.id AS event_id,
            e.event_date,
            COALESCE(m.wasra_number, we.wasra_number_snapshot) AS wasra_number,
            COALESCE(NULLIF(TRIM(BOTH FROM we.entry_name), ''::text), NULLIF(concat_ws(' '::text, COALESCE(NULLIF(TRIM(BOTH FROM m.preferred_name), ''::text), NULLIF(TRIM(BOTH FROM m.first_name), ''::text), NULLIF(TRIM(BOTH FROM we.first_name_snapshot), ''::text)), COALESCE(NULLIF(TRIM(BOTH FROM m.surname), ''::text), NULLIF(TRIM(BOTH FROM we.surname_snapshot), ''::text))), ''::text), NULLIF(TRIM(BOTH FROM we.surname_snapshot), ''::text), 'Unknown competitor'::text) AS competitor_name,
                CASE
                    WHEN ((m.firearms_authority_status = 'recorded'::text) OR (NULLIF(m.firearms_authority, ''::text) IS NOT NULL) OR (NULLIF(we.firearms_authority_snapshot, ''::text) IS NOT NULL)) THEN 'Recorded'::text
                    ELSE 'Collect FAL'::text
                END AS firearms_authority_display,
            we.target_type,
            we.distance,
            COALESCE(cm.shooting_class, we.shooting_class_snapshot) AS shooting_class,
            we."position",
            max(ba.bay_number) FILTER (WHERE (ba.detail_number = 1)) AS d1,
            max(ba.bay_number) FILTER (WHERE (ba.detail_number = 2)) AS d2,
            max(ba.bay_number) FILTER (WHERE (ba.detail_number = 3)) AS d3,
            max(ba.bay_number) FILTER (WHERE (ba.detail_number = 4)) AS d4,
            string_agg(DISTINCT va.role, ', '::text) AS volunteer_role,
            string_agg(DISTINCT ('D'::text || (va.detail_number)::text), ', '::text) AS volunteer_detail,
            we.attendance_status,
            esi.signed_in_at,
            esi.warning_code
           FROM ((((((weekly_entries we
             JOIN events e ON ((e.id = we.event_id)))
             LEFT JOIN members m ON ((m.id = we.member_id)))
             LEFT JOIN class_mappings cm ON ((cm.id = we.class_mapping_id)))
             LEFT JOIN bay_assignments ba ON ((ba.weekly_entry_id = we.id)))
             LEFT JOIN volunteer_assignments va ON (((va.event_id = we.event_id) AND ((va.weekly_entry_id = we.id) OR (va.member_id = we.member_id)))))
             LEFT JOIN event_sign_ins esi ON (((esi.event_id = we.event_id) AND (esi.weekly_entry_id = we.id))))
          WHERE (we.attendance_status <> 'withdrawn'::text)
          GROUP BY we.id, e.id, e.event_date, m.wasra_number, m.preferred_name, m.first_name, m.surname, m.firearms_authority_status, m.firearms_authority, cm.shooting_class, esi.signed_in_at, esi.warning_code) staff_only
  WHERE (current_staff_role() IS NOT NULL);

-- view: score_details
create or replace view public.score_details as  SELECT s.id,
    s.event_id,
    e.event_date,
    s.weekly_entry_id,
    we.weid,
    we.wasra_number_snapshot AS wasra,
    COALESCE(NULLIF(TRIM(BOTH FROM concat_ws(' '::text, COALESCE(NULLIF(m.preferred_name, ''::text), m.first_name), m.surname)), ''::text), NULLIF(TRIM(BOTH FROM concat_ws(' '::text, we.first_name_snapshot, we.surname_snapshot)), ''::text), we.entry_name) AS name,
    lower(TRIM(BOTH FROM we.distance)) AS distance,
    score_class_name(cm.fkcid, we.shooting_class_snapshot) AS class_name,
    we."position",
    upper("left"(COALESCE(we.target_type, ''::text), 1)) AS target_type,
    COALESCE(we.championship_score_eligible, false) AS eligible,
    s.detail,
    s.score,
    s.inners,
    s.source
   FROM ((((scores s
     JOIN events e ON ((e.id = s.event_id)))
     JOIN weekly_entries we ON ((we.id = s.weekly_entry_id)))
     LEFT JOIN class_mappings cm ON ((cm.id = we.class_mapping_id)))
     LEFT JOIN LATERAL ( SELECT members.first_name,
            members.surname,
            members.preferred_name
           FROM members
          WHERE (members.wasra_number = we.wasra_number_snapshot)
          ORDER BY members.is_active DESC NULLS LAST, members.id
         LIMIT 1) m ON (true));

-- view: visitor_search
create or replace view public.visitor_search as  SELECT visitor_id,
    temporary_number,
    first_name,
    surname,
    firearms_authority_status,
    declaration_received,
    is_active,
    created_at,
    updated_at
   FROM ( SELECT visitors.id AS visitor_id,
            visitors.temporary_number,
            visitors.first_name,
            visitors.surname,
            visitors.firearms_authority_status,
            visitors.declaration_received,
            visitors.is_active,
            visitors.created_at,
            visitors.updated_at
           FROM visitors
          WHERE (visitors.is_active = true)) staff_only
  WHERE (current_staff_role() IS NOT NULL);

-- view: weekly_entry_legacy_export
create or replace view public.weekly_entry_legacy_export as  SELECT "WeeklyEntryID",
    "EventDate",
    "CName",
    "FKMEMID",
    "BookingID",
    "TargetType",
    "Distance",
    "CScore",
    "D1",
    "D2",
    "D3",
    "D4",
    "FKCID",
    "FKMCID",
    "DidNotStart"
   FROM ( SELECT we.id AS "WeeklyEntryID",
            e.event_date AS "EventDate",
            COALESCE(NULLIF(concat_ws(' '::text, m.preferred_name, m.surname), ''::text), NULLIF(concat_ws(' '::text, m.first_name, m.surname), ''::text), we.entry_name) AS "CName",
            COALESCE(m.wasra_number, we.wasra_number_snapshot) AS "FKMEMID",
            we.source_booking_id AS "BookingID",
            we.target_type AS "TargetType",
            we.distance AS "Distance",
                CASE
                    WHEN we.championship_score_eligible THEN 'Y'::text
                    ELSE 'N'::text
                END AS "CScore",
            max(ba.bay_number) FILTER (WHERE (ba.detail_number = 1)) AS "D1",
            max(ba.bay_number) FILTER (WHERE (ba.detail_number = 2)) AS "D2",
            max(ba.bay_number) FILTER (WHERE (ba.detail_number = 3)) AS "D3",
            max(ba.bay_number) FILTER (WHERE (ba.detail_number = 4)) AS "D4",
            cm.fkcid AS "FKCID",
            cm.mcid AS "FKMCID",
            (we.attendance_status = 'did_not_start'::text) AS "DidNotStart"
           FROM ((((weekly_entries we
             JOIN events e ON ((e.id = we.event_id)))
             LEFT JOIN members m ON ((m.id = we.member_id)))
             LEFT JOIN class_mappings cm ON ((cm.id = we.class_mapping_id)))
             LEFT JOIN bay_assignments ba ON ((ba.weekly_entry_id = we.id)))
          GROUP BY we.id, e.event_date, m.wasra_number, m.preferred_name, m.first_name, m.surname, cm.fkcid, cm.mcid) staff_only
  WHERE (current_staff_role() IS NOT NULL);

-- function: add_late_entry_and_sign_in
CREATE OR REPLACE FUNCTION public.add_late_entry_and_sign_in(p_event_id bigint, p_member_id bigint, p_target_type text, p_distance text, p_shooting_class text, p_position text DEFAULT NULL::text, p_d1 integer DEFAULT NULL::integer, p_d2 integer DEFAULT NULL::integer, p_d3 integer DEFAULT NULL::integer, p_d4 integer DEFAULT NULL::integer, p_championship_score_eligible boolean DEFAULT false, p_membership_warning_acknowledged boolean DEFAULT false, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event public.events%rowtype;
    v_member public.members%rowtype;
    v_existing_entry public.weekly_entries%rowtype;
    v_entry public.weekly_entries%rowtype;
    v_sign_in public.event_sign_ins%rowtype;
    v_class_mapping_id bigint;
    v_membership_status text;
    v_firearms_display text;
    v_warning_code text;
    v_target_type text;
    v_distance text;
    v_shooting_class text;
    v_source_ticket text;
    v_bays integer[];
    v_detail integer;
    v_bay integer;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser', 'sign_in') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'This account is not authorised to add late entries.'
        );
    end if;

    if p_event_id is null or p_member_id is null then
        return jsonb_build_object(
            'outcome', 'invalid_request',
            'message', 'Event ID and member ID are required.'
        );
    end if;

    select * into v_event
    from public.events
    where id = p_event_id
    for update;

    if v_event.id is null then
        return jsonb_build_object(
            'outcome', 'event_not_found',
            'message', 'The selected event could not be found.'
        );
    end if;

    if v_event.status <> 'open' or v_event.sign_in_open = false then
        return jsonb_build_object(
            'outcome', 'event_not_open',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'message', 'The selected event is not open for sign-in.'
        );
    end if;

    select * into v_member
    from public.members
    where id = p_member_id
      and is_active = true;

    if v_member.id is null then
        return jsonb_build_object(
            'outcome', 'member_not_found',
            'message', 'The selected active member could not be found.'
        );
    end if;

    -- Prevent two operators from adding the same member simultaneously.
    perform pg_advisory_xact_lock(
        hashtextextended(v_event.id::text || ':member:' || v_member.id::text, 0)
    );

    select * into v_existing_entry
    from public.weekly_entries
    where event_id = v_event.id
      and member_id = v_member.id
      and attendance_status <> 'withdrawn'
    order by id
    limit 1;

    if v_existing_entry.id is not null then
        return jsonb_build_object(
            'outcome', 'member_already_entered',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'weekly_entry_id', v_existing_entry.id,
            'member_id', v_member.id,
            'wasra_number', v_member.wasra_number,
            'competitor_name', concat_ws(
                ' ',
                coalesce(nullif(v_member.preferred_name, ''), v_member.first_name),
                v_member.surname
            ),
            'attendance_status', v_existing_entry.attendance_status,
            'message', 'This member already has an entry for the selected event.'
        );
    end if;

    v_target_type := upper(trim(coalesce(p_target_type, '')));
    if v_target_type not in ('E', 'P') then
        return jsonb_build_object(
            'outcome', 'invalid_target_type',
            'message', 'Target type must be E for Electronic or P for Paper.'
        );
    end if;

    v_distance := trim(coalesce(p_distance, ''));
    if v_distance = '' then
        return jsonb_build_object(
            'outcome', 'invalid_distance',
            'message', 'Distance is required.'
        );
    end if;

    v_shooting_class := trim(coalesce(p_shooting_class, ''));
    if v_shooting_class = '' then
        return jsonb_build_object(
            'outcome', 'invalid_shooting_class',
            'message', 'Shooting class is required.'
        );
    end if;

    v_bays := array[p_d1, p_d2, p_d3, p_d4];
    for v_detail in 1..4 loop
        v_bay := v_bays[v_detail];
        if v_bay is not null and (v_bay < 1 or v_bay > 99) then
            return jsonb_build_object(
                'outcome', 'invalid_bay',
                'detail_number', v_detail,
                'bay_number', v_bay,
                'message', 'Bay numbers must be between 1 and 99.'
            );
        end if;
    end loop;

    select renewal_status into v_membership_status
    from public.membership_periods
    where member_id = v_member.id
    order by membership_year desc, id desc
    limit 1;

    v_membership_status := coalesce(v_membership_status, 'unknown');

    if v_membership_status in ('renewal_required', 'not_member')
       and not p_membership_warning_acknowledged then
        return jsonb_build_object(
            'outcome', 'membership_acknowledgement_required',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'member_id', v_member.id,
            'wasra_number', v_member.wasra_number,
            'competitor_name', concat_ws(
                ' ',
                coalesce(nullif(v_member.preferred_name, ''), v_member.first_name),
                v_member.surname
            ),
            'membership_status', v_membership_status,
            'message', 'A membership warning must be acknowledged before adding this late entry.'
        );
    end if;

    v_firearms_display := case
        when v_member.firearms_authority_status = 'recorded'
          or nullif(trim(coalesce(v_member.firearms_authority, '')), '') is not null
            then 'Recorded'
        when v_member.firearms_authority_status = 'not_required'
            then 'Not required'
        else 'Collect FAL'
    end;

    v_warning_code := case
        when v_firearms_display = 'Collect FAL' then 'collect_fal'
        when v_membership_status in ('renewal_required', 'not_member')
            then 'membership_' || v_membership_status
        else null
    end;

    select id into v_class_mapping_id
    from public.class_mappings
    where is_active = true
      and lower(distance) = lower(v_distance)
      and (
          lower(shooting_class) = lower(v_shooting_class)
          or lower(source_shooting_class) = lower(v_shooting_class)
      )
    order by
        case when lower(shooting_class) = lower(v_shooting_class) then 0 else 1 end,
        id
    limit 1;

    v_source_ticket := 'late-'
        || to_char(v_event.event_date, 'YYYYMMDD')
        || '-'
        || v_member.wasra_number::text
        || '-'
        || floor(extract(epoch from clock_timestamp()) * 1000)::bigint::text;

    insert into public.weekly_entries(
        event_id,
        member_id,
        source_ticket_number,
        entry_name,
        first_name_snapshot,
        surname_snapshot,
        wasra_number_snapshot,
        firearms_authority_snapshot,
        target_type,
        distance,
        class_mapping_id,
        shooting_class_snapshot,
        position,
        championship_score_eligible,
        entry_type,
        attendance_status,
        import_warning
    )
    values(
        v_event.id,
        v_member.id,
        v_source_ticket,
        concat_ws(
            ' ',
            coalesce(nullif(v_member.preferred_name, ''), v_member.first_name),
            v_member.surname
        ),
        v_member.first_name,
        v_member.surname,
        v_member.wasra_number,
        v_member.firearms_authority,
        v_target_type,
        v_distance,
        v_class_mapping_id,
        v_shooting_class,
        nullif(trim(coalesce(p_position, '')), ''),
        coalesce(p_championship_score_eligible, false),
        'late_entry',
        'signed_in',
        case
            when v_class_mapping_id is null then 'Late entry class was not matched to class_mappings'
            else null
        end
    )
    returning * into v_entry;

    for v_detail in 1..4 loop
        v_bay := v_bays[v_detail];
        if v_bay is not null then
            insert into public.bay_assignments(
                weekly_entry_id,
                detail_number,
                bay_number,
                assignment_type
            )
            values(
                v_entry.id,
                v_detail,
                v_bay,
                'manual'
            );
        end if;
    end loop;

    insert into public.event_sign_ins(
        event_id,
        weekly_entry_id,
        member_id,
        status,
        scanned_value,
        signed_in_at,
        signed_in_by,
        warning_code,
        warning_acknowledged_at,
        warning_acknowledged_by,
        notes
    )
    values(
        v_event.id,
        v_entry.id,
        v_member.id,
        'late_entry',
        v_member.wasra_number::text,
        now(),
        (select auth.uid()),
        v_warning_code,
        case
            when v_membership_status in ('renewal_required', 'not_member')
                 and p_membership_warning_acknowledged
                then now()
            else null
        end,
        case
            when v_membership_status in ('renewal_required', 'not_member')
                 and p_membership_warning_acknowledged
                then (select auth.uid())
            else null
        end,
        nullif(trim(coalesce(p_notes, '')), '')
    )
    returning * into v_sign_in;

    return jsonb_build_object(
        'outcome', case
            when v_warning_code is null then 'late_entry_signed_in'
            else 'late_entry_signed_in_with_warning'
        end,
        'message', case
            when v_warning_code = 'collect_fal'
                then 'Late entry added and signed in. Collect firearms authority details.'
            when v_warning_code is not null
                then 'Late entry added and signed in with a membership warning.'
            else 'Late entry added and signed in successfully.'
        end,
        'event_id', v_event.id,
        'event_date', v_event.event_date,
        'weekly_entry_id', v_entry.id,
        'sign_in_id', v_sign_in.id,
        'member_id', v_member.id,
        'wasra_number', v_member.wasra_number,
        'competitor_name', v_entry.entry_name,
        'entry_type', v_entry.entry_type,
        'signed_in_at', v_sign_in.signed_in_at,
        'warning_code', v_warning_code,
        'membership_status', v_membership_status,
        'firearms_authority_display', v_firearms_display,
        'target_type', v_entry.target_type,
        'distance', v_entry.distance,
        'shooting_class', v_entry.shooting_class_snapshot,
        'position', v_entry.position,
        'class_mapping_matched', v_class_mapping_id is not null,
        'd1', p_d1,
        'd2', p_d2,
        'd3', p_d3,
        'd4', p_d4,
        'volunteer_role', null,
        'volunteer_detail', null
    );
end;
$function$;

-- function: admin_list_entry_events
CREATE OR REPLACE FUNCTION public.admin_list_entry_events()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
begin
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may do this.');
    end if;

    return jsonb_build_object('outcome', 'ok', 'events', coalesce((
        select jsonb_agg(x order by x.event_date desc, x.id desc)
        from (
            select e.id, e.event_date, e.name, e.entries_open, e.calendar_status,
                   (select count(*) from public.entry_submissions s where s.event_id = e.id) as entry_count
            from public.events e
            order by e.event_date desc, e.id desc
            limit 40
        ) x
    ), '[]'::jsonb));
end;
$function$;

-- function: admin_list_invites
CREATE OR REPLACE FUNCTION public.admin_list_invites()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
    if coalesce(public.current_staff_role(), '') <> 'admin' then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator may view invites.');
    end if;

    return jsonb_build_object('outcome', 'ok', 'invites', coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', i.id, 'wasra_number', i.wasra_number, 'email', i.email,
            'name', trim(coalesce(m.first_name, '') || ' ' || coalesce(m.surname, '')),
            'status', case when i.status = 'sent' and u.last_sign_in_at is not null then 'joined' else i.status end,
            'message', i.message, 'sent_at', i.sent_at, 'send_count', i.send_count
        ) order by m.surname, m.first_name, i.wasra_number)
        from public.member_invites i
        left join public.members m on m.id = i.member_id
        left join auth.users u on u.id = i.user_id
    ), '[]'::jsonb));
end;
$function$;

-- function: admin_load_invites
CREATE OR REPLACE FUNCTION public.admin_load_invites(p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r jsonb;
    v_wasra integer;
    v_email text;
    v_member public.members%rowtype;
    v_existing public.member_invites%rowtype;
    c_added integer := 0;
    c_updated integer := 0;
    c_unchanged integer := 0;
    c_has_login integer := 0;
    problems jsonb := '[]'::jsonb;
    v_line integer := 0;
begin
    if coalesce(public.current_staff_role(), '') <> 'admin' then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator may load invites.');
    end if;
    if jsonb_typeof(p_rows) <> 'array' then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'No rows were sent.');
    end if;

    for r in select * from jsonb_array_elements(p_rows)
    loop
        v_line := v_line + 1;
        v_email := lower(trim(coalesce(r ->> 'email', '')));
        if coalesce(r ->> 'wasra', '') !~ '^\s*[0-9]{1,6}\s*$' then
            problems := problems || jsonb_build_object('line', v_line, 'wasra', r ->> 'wasra', 'email', v_email, 'problem', 'No valid WASRA number');
            continue;
        end if;
        v_wasra := trim(r ->> 'wasra')::integer;
        if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
            problems := problems || jsonb_build_object('line', v_line, 'wasra', v_wasra, 'email', v_email, 'problem', 'No valid email address');
            continue;
        end if;

        v_member := null;
        select * into v_member from public.members m
        where m.wasra_number = v_wasra and m.is_active = true
        order by m.id limit 1;
        if v_member.id is null then
            problems := problems || jsonb_build_object('line', v_line, 'wasra', v_wasra, 'email', v_email, 'problem', 'Not a current member');
            continue;
        end if;

        v_existing := null;
        select * into v_existing from public.member_invites where wasra_number = v_wasra;

        if v_existing.id is null then
            if exists (select 1 from public.member_accounts where wasra_number = v_wasra) then
                insert into public.member_invites (wasra_number, member_id, email, status, message)
                values (v_wasra, v_member.id, v_email, 'skipped', 'Already has a member login');
                c_has_login := c_has_login + 1;
            else
                insert into public.member_invites (wasra_number, member_id, email)
                values (v_wasra, v_member.id, v_email);
                c_added := c_added + 1;
            end if;
        elsif v_existing.email = v_email then
            c_unchanged := c_unchanged + 1;
        elsif v_existing.status in ('pending', 'failed') then
            -- New email for someone not yet invited: take it and queue again.
            update public.member_invites
            set email = v_email, status = 'pending', message = null, member_id = v_member.id
            where id = v_existing.id;
            c_updated := c_updated + 1;
        else
            problems := problems || jsonb_build_object('line', v_line, 'wasra', v_wasra, 'email', v_email,
                'problem', 'Already invited at ' || v_existing.email || ' - email not changed');
        end if;
    end loop;

    return jsonb_build_object('outcome', 'loaded', 'added', c_added, 'updated', c_updated,
        'unchanged', c_unchanged, 'already_have_login', c_has_login, 'problems', problems);
end;
$function$;

-- function: admin_requeue_invite
CREATE OR REPLACE FUNCTION public.admin_requeue_invite(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
    if coalesce(public.current_staff_role(), '') <> 'admin' then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator may resend invites.');
    end if;
    update public.member_invites set status = 'pending', message = null
    where id = p_id and status in ('sent', 'failed');
    if not found then
        return jsonb_build_object('outcome', 'not_found', 'message', 'That invite cannot be resent.');
    end if;
    return jsonb_build_object('outcome', 'ok');
end;
$function$;

-- function: cancel_my_entry
CREATE OR REPLACE FUNCTION public.cancel_my_entry(p_entry_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_wasra integer;
    v_open boolean;
    v_found bigint;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in', 'message', 'Please sign in first.');
    end if;
    select wasra_number into v_wasra from public.member_accounts where user_id = auth.uid();

    select s.id, coalesce(e.entries_open, false) into v_found, v_open
    from public.entry_submissions s join public.events e on e.id = s.event_id
    where s.id = p_entry_id and s.wasra_number = v_wasra;

    if v_found is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Entry not found.');
    end if;
    if not v_open then
        return jsonb_build_object('outcome', 'closed',
            'message', 'Entries for that event are closed. Contact an organiser to change it.');
    end if;

    delete from public.entry_submissions where id = v_found;
    return jsonb_build_object('outcome', 'ok');
end;
$function$;

-- function: championship_standings
CREATE OR REPLACE FUNCTION public.championship_standings(p_season integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_result jsonb;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;

    with named as (
        select s.*,
               coalesce(
                   nullif(trim(concat_ws(' ', coalesce(nullif(m.preferred_name, ''), m.first_name), m.surname)), ''),
                   s.member_name, 'Member ' || s.wasra_number) as display_name
        from public.championship_scores s
        left join lateral (
            select first_name, surname, preferred_name from public.members
            where wasra_number = s.wasra_number order by is_active desc nulls last, id limit 1
        ) m on true
        where s.season = p_season
    ),
    ranked as (
        select n.*, row_number() over (
            partition by wasra_number, class_name, distance
            order by score desc, night, detail) as pos
        from named n
    ),
    best as (
        select wasra_number, class_name, distance, max(display_name) as display_name,
               count(*) as counted, sum(score) as total, coalesce(sum(inners), 0) as inners,
               array_agg(score order by score desc, night) as scores
        from ranked
        where (distance = '50m' and pos <= 10) or (distance = '90m' and pos <= 5)
        group by wasra_number, class_name, distance
    ),
    s50 as (
        select class_name, wasra_number, display_name, counted, total, scores,
               rank() over (partition by class_name order by total desc) as rnk
        from best where distance = '50m'
    ),
    s90 as (
        select class_name, wasra_number, display_name, counted, total, inners, scores,
               rank() over (partition by class_name order by total desc, inners desc) as rnk
        from best where distance = '90m'
    ),
    dual as (
        select a.class_name, a.wasra_number, a.display_name,
               a.counted as n50, b.counted as n90, a.total as total50, b.total as total90,
               b.inners, a.total + b.total as total,
               rank() over (partition by a.class_name order by a.total + b.total desc, b.inners desc) as rnk
        from s50 a join s90 b on a.wasra_number = b.wasra_number and a.class_name = b.class_name
    )
    select jsonb_build_object(
        'outcome', 'ok',
        'season', p_season,
        'last_night', (select max(night) from public.championship_scores where season = p_season),
        'loaded_at', (select max(loaded_at) from public.championship_loads where season = p_season),
        'standings_50m', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'counted', counted, 'total', total, 'scores', scores) order by class_name, rnk, display_name) from s50), '[]'::jsonb),
        'standings_90m', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'counted', counted, 'total', total, 'inners', inners, 'scores', scores) order by class_name, rnk, display_name) from s90), '[]'::jsonb),
        'standings_dual', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'n50', n50, 'n90', n90, 'total50', total50, 'total90', total90, 'inners', inners, 'total', total)
            order by class_name, rnk, display_name) from dual), '[]'::jsonb)
    ) into v_result;

    return v_result;
end;
$function$;

-- function: club_monthly_averages
CREATE OR REPLACE FUNCTION public.club_monthly_averages()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;
    return jsonb_build_object('outcome', 'ok', 'rows', coalesce((
        select jsonb_agg(jsonb_build_object('month', m, 'distance', distance, 'class_name', class_name,
                   'target_type', target_type, 'avg', avg_score, 'best', best, 'scores', n, 'shooters', shooters)
               order by m, distance, class_name)
        from (
            select to_char(date_trunc('month', event_date), 'YYYY-MM') as m, distance, class_name, target_type,
                   round(avg(score), 2) as avg_score, max(score) as best, count(*) as n, count(distinct wasra) as shooters
            from public.score_details
            group by 1, 2, 3, 4
        ) x
    ), '[]'::jsonb));
end;
$function$;

-- function: create_and_sign_in_visitor
CREATE OR REPLACE FUNCTION public.create_and_sign_in_visitor(p_event_id bigint, p_first_name text, p_surname text, p_firearms_authority_status text, p_firearms_authority text DEFAULT NULL::text, p_date_of_birth date DEFAULT NULL::date, p_declaration_received boolean DEFAULT false, p_host_member_id bigint DEFAULT NULL::bigint, p_assigned_bay integer DEFAULT NULL::integer, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event public.events%rowtype;
    v_visitor public.visitors%rowtype;
    v_event_visit public.event_visitors%rowtype;
    v_first_name text;
    v_surname text;
    v_authority_status text;
    v_authority text;
    v_host_name text;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser', 'sign_in') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'This account is not authorised to sign in visitors.'
        );
    end if;

    if p_event_id is null then
        return jsonb_build_object(
            'outcome', 'invalid_request',
            'message', 'An event ID is required.'
        );
    end if;

    select * into v_event
    from public.events
    where id = p_event_id
    for update;

    if v_event.id is null then
        return jsonb_build_object(
            'outcome', 'event_not_found',
            'message', 'The selected event could not be found.'
        );
    end if;

    if v_event.status <> 'open' or v_event.sign_in_open = false then
        return jsonb_build_object(
            'outcome', 'event_not_open',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'message', 'The selected event is not open for sign-in.'
        );
    end if;

    v_first_name := trim(coalesce(p_first_name, ''));
    v_surname := trim(coalesce(p_surname, ''));

    if v_first_name = '' then
        return jsonb_build_object(
            'outcome', 'invalid_first_name',
            'message', 'Visitor first name is required.'
        );
    end if;

    if v_surname = '' then
        return jsonb_build_object(
            'outcome', 'invalid_surname',
            'message', 'Visitor surname is required.'
        );
    end if;

    v_authority_status := lower(trim(coalesce(p_firearms_authority_status, '')));

    if v_authority_status not in (
        'recorded', 'declaration', 'collect', 'not_required', 'unknown'
    ) then
        return jsonb_build_object(
            'outcome', 'invalid_authority_status',
            'message', 'Invalid firearm authority status.'
        );
    end if;

    v_authority := nullif(trim(coalesce(p_firearms_authority, '')), '');

    if v_authority_status = 'recorded' and v_authority is null then
        return jsonb_build_object(
            'outcome', 'firearms_authority_required',
            'message', 'Enter the firearm authority number.'
        );
    end if;

    if v_authority_status = 'declaration' and p_date_of_birth is null then
        return jsonb_build_object(
            'outcome', 'date_of_birth_required',
            'message', 'Date of birth is required when using a declaration.'
        );
    end if;

    if v_authority_status = 'declaration'
       and not coalesce(p_declaration_received, false) then
        return jsonb_build_object(
            'outcome', 'declaration_required',
            'message', 'Confirm that the visitor declaration was received.'
        );
    end if;

    if p_date_of_birth is not null and p_date_of_birth >= current_date then
        return jsonb_build_object(
            'outcome', 'invalid_date_of_birth',
            'message', 'Enter a valid visitor date of birth.'
        );
    end if;

    if p_assigned_bay is not null
       and (p_assigned_bay < 1 or p_assigned_bay > 99) then
        return jsonb_build_object(
            'outcome', 'invalid_bay',
            'bay_number', p_assigned_bay,
            'message', 'The assigned bay must be between 1 and 99.'
        );
    end if;

    if p_host_member_id is not null then
        select concat_ws(
            ' ',
            coalesce(nullif(m.preferred_name, ''), m.first_name),
            m.surname
        )
        into v_host_name
        from public.members m
        where m.id = p_host_member_id
          and m.is_active = true;

        if v_host_name is null then
            return jsonb_build_object(
                'outcome', 'host_member_not_found',
                'message', 'The selected host member could not be found.'
            );
        end if;
    end if;

    perform pg_advisory_xact_lock(
        hashtextextended(
            lower(v_first_name) || ':' || lower(v_surname) || ':' ||
            coalesce(p_date_of_birth::text, ''),
            0
        )
    );

    select * into v_visitor
    from public.visitors
    where is_active = true
      and lower(first_name) = lower(v_first_name)
      and lower(surname) = lower(v_surname)
      and (p_date_of_birth is null or date_of_birth = p_date_of_birth)
    order by id
    limit 1;

    if v_visitor.id is not null then
        return jsonb_build_object(
            'outcome', 'possible_existing_visitor',
            'message', 'A visitor with this name already exists. Use returning visitor sign-in.',
            'visitor_id', v_visitor.id,
            'temporary_number', v_visitor.temporary_number,
            'first_name', v_visitor.first_name,
            'surname', v_visitor.surname,
            'firearms_authority_status', v_visitor.firearms_authority_status
        );
    end if;

    insert into public.visitors (
        first_name,
        surname,
        date_of_birth,
        firearms_authority,
        firearms_authority_status,
        declaration_received,
        is_active,
        notes,
        created_by
    )
    values (
        v_first_name,
        v_surname,
        p_date_of_birth,
        v_authority,
        v_authority_status,
        coalesce(p_declaration_received, false),
        true,
        nullif(trim(coalesce(p_notes, '')), ''),
        (select auth.uid())
    )
    returning * into v_visitor;

    insert into public.event_visitors (
        event_id,
        visitor_id,
        full_name,
        date_of_birth,
        firearms_authority,
        firearms_authority_status,
        wapol_declaration_completed,
        host_member_id,
        assigned_bay,
        signed_in_at,
        signed_in_by,
        notes
    )
    values (
        v_event.id,
        v_visitor.id,
        concat_ws(' ', v_visitor.first_name, v_visitor.surname),
        v_visitor.date_of_birth,
        v_visitor.firearms_authority,
        v_visitor.firearms_authority_status,
        v_visitor.declaration_received,
        p_host_member_id,
        p_assigned_bay,
        now(),
        (select auth.uid()),
        nullif(trim(coalesce(p_notes, '')), '')
    )
    returning * into v_event_visit;

    return jsonb_build_object(
        'outcome', case
            when v_authority_status in ('collect', 'unknown')
                then 'visitor_signed_in_with_warning'
            else 'visitor_signed_in'
        end,
        'message', case
            when v_authority_status = 'recorded'
                then 'Visitor created and signed in successfully.'
            when v_authority_status = 'declaration'
                then 'Visitor created and signed in with declaration recorded.'
            when v_authority_status = 'collect'
                then 'Visitor signed in. Collect firearm authority details.'
            when v_authority_status = 'not_required'
                then 'Visitor created and signed in successfully.'
            else 'Visitor signed in with an authority-status warning.'
        end,
        'event_id', v_event.id,
        'event_date', v_event.event_date,
        'event_visitor_id', v_event_visit.id,
        'visitor_id', v_visitor.id,
        'temporary_number', v_visitor.temporary_number,
        'first_name', v_visitor.first_name,
        'surname', v_visitor.surname,
        'visitor_name', concat_ws(' ', v_visitor.first_name, v_visitor.surname),
        'firearms_authority_status', v_visitor.firearms_authority_status,
        'declaration_received', v_visitor.declaration_received,
        'assigned_bay', v_event_visit.assigned_bay,
        'host_member_id', p_host_member_id,
        'host_member_name', v_host_name,
        'signed_in_at', v_event_visit.signed_in_at
    );
end;
$function$;

-- function: create_calendar_event
CREATE OR REPLACE FUNCTION public.create_calendar_event(p_event_date date, p_name text, p_event_type text DEFAULT 'weekly_competition'::text, p_start_time time without time zone DEFAULT NULL::time without time zone, p_end_time time without time zone DEFAULT NULL::time without time zone, p_description text DEFAULT NULL::text, p_discipline text DEFAULT NULL::text, p_location_name text DEFAULT NULL::text, p_make_active boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event public.events%rowtype;
    v_assignments_required boolean;
    v_nominations_required boolean;
begin
    v_role := public.current_staff_role();
    if v_role is null or v_role not in ('admin','organiser') then
        return jsonb_build_object('outcome','not_authorised','message','Only an administrator or organiser may create events.');
    end if;

    if p_event_date is null or nullif(trim(coalesce(p_name,'')),'') is null then
        return jsonb_build_object('outcome','invalid_request','message','Event date and name are required.');
    end if;

    if p_event_type not in ('weekly_competition','friday_competition','special_competition','practice','test') then
        return jsonb_build_object('outcome','invalid_event_type','message','The selected event type is invalid.');
    end if;

    if p_start_time is not null and p_end_time is not null and p_end_time <= p_start_time then
        return jsonb_build_object('outcome','invalid_times','message','End time must be later than start time.');
    end if;

    v_assignments_required := p_event_type in ('weekly_competition','special_competition');
    v_nominations_required := p_event_type in ('weekly_competition','special_competition');

    if exists (
        select 1 from public.events
        where event_date = p_event_date and lower(name) = lower(trim(p_name))
    ) then
        return jsonb_build_object('outcome','event_already_exists','message','An event with this date and name already exists.');
    end if;

    if p_make_active then
        update public.events set is_active_event = false where is_active_event = true;
    end if;

    insert into public.events(
        event_date,name,status,sign_in_open,is_test,created_by,
        event_type,description,start_time,end_time,calendar_status,is_active_event,
        nominations_required,assignments_required,assignments_imported,volunteers_imported,
        allow_walk_ins,allow_visitors,discipline,location_name,detail_count,calendar_source
    ) values (
        p_event_date,trim(p_name),
        'open',
        p_make_active,
        p_event_type = 'test',
        (select auth.uid()),
        p_event_type,nullif(trim(coalesce(p_description,'')),''),p_start_time,p_end_time,
        case when p_make_active then 'open' else 'scheduled' end,
        p_make_active,
        v_nominations_required,v_assignments_required,false,false,
        true,true,nullif(trim(coalesce(p_discipline,'')),''),
        nullif(trim(coalesce(p_location_name,'')),''),4,'manual'
    ) returning * into v_event;

    return jsonb_build_object(
        'outcome','event_created','message','Calendar event created successfully.',
        'event_id',v_event.id,'event_date',v_event.event_date,'name',v_event.name,
        'event_type',v_event.event_type,'calendar_status',v_event.calendar_status,
        'is_active_event',v_event.is_active_event,'assignments_required',v_event.assignments_required
    );
end;
$function$;

-- function: current_staff_role
CREATE OR REPLACE FUNCTION public.current_staff_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select role from public.user_profiles where user_id=(select auth.uid()) and is_active=true
$function$;

-- function: delete_event_entry
CREATE OR REPLACE FUNCTION public.delete_event_entry(p_entry_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
begin
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may do this.');
    end if;

    delete from public.entry_submissions where id = p_entry_id;
    if not found then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Entry not found.');
    end if;
    return jsonb_build_object('outcome', 'ok');
end;
$function$;

-- function: delete_event_score
CREATE OR REPLACE FUNCTION public.delete_event_score(p_event_id bigint, p_weekly_entry_id bigint, p_detail integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
    v_n integer;
begin
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may remove scores.');
    end if;
    delete from public.scores
    where event_id = p_event_id and weekly_entry_id = p_weekly_entry_id and detail = p_detail;
    get diagnostics v_n = row_count;
    return jsonb_build_object('outcome', case when v_n > 0 then 'deleted' else 'not_found' end);
end;
$function$;

-- function: entry_options
CREATE OR REPLACE FUNCTION public.entry_options()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select jsonb_build_object(
        'classes', coalesce((
            select jsonb_agg(
                jsonb_build_object(
                    'source_shooting_class', c.source_shooting_class,
                    'distance', c.distance
                ) order by c.distance, c.id
            )
            from public.class_mappings c
            where c.is_active is not false
              and c.source_shooting_class is not null
              and c.distance is not null
        ), '[]'::jsonb)
    );
$function$;

-- function: event_score_sheet
CREATE OR REPLACE FUNCTION public.event_score_sheet(p_event_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
    v_date date;
begin
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may enter scores.');
    end if;
    select event_date into v_date from public.events where id = p_event_id;
    if v_date is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;

    return jsonb_build_object('outcome', 'ok', 'event_id', p_event_id, 'event_date', v_date,
      'entries', coalesce((
        select jsonb_agg(x order by x.distance, x.name)
        from (
            select we.id as weekly_entry_id,
                   we.weid,
                   we.wasra_number_snapshot as wasra,
                   coalesce(nullif(trim(concat_ws(' ', we.first_name_snapshot, we.surname_snapshot)), ''), we.entry_name) as name,
                   lower(trim(we.distance)) as distance,
                   public.score_class_name(cm.fkcid, we.shooting_class_snapshot) as class_name,
                   upper(left(coalesce(we.target_type, ''), 1)) as target_type,
                   coalesce(we.championship_score_eligible, false) as eligible,
                   (select jsonb_object_agg(ba.detail_number::text, ba.bay_number)
                      from public.bay_assignments ba where ba.weekly_entry_id = we.id) as bays,
                   (select jsonb_object_agg(s.detail::text, jsonb_build_object('score', s.score, 'inners', s.inners, 'source', s.source))
                      from public.scores s where s.weekly_entry_id = we.id) as scores
            from public.weekly_entries we
            left join public.class_mappings cm on cm.id = we.class_mapping_id
            where we.event_id = p_event_id
        ) x
      ), '[]'::jsonb));
end;
$function$;

-- function: event_start_list
CREATE OR REPLACE FUNCTION public.event_start_list(p_event_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_date date;
    v_next integer;
    r record;
    v_new jsonb := '[]'::jsonb;
begin
    v_role := public.current_staff_role();
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised',
            'message', 'Only an administrator or organiser may build start lists.');
    end if;

    select event_date into v_date from public.events where id = p_event_id;
    if v_date is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;

    perform pg_advisory_xact_lock(7770019);

    select coalesce(max(weid), 0) + 1 into v_next from public.weekly_entries;

    for r in
        select we.id from public.weekly_entries we
        where we.event_id = p_event_id and we.weid is null
        order by we.id
    loop
        update public.weekly_entries set weid = v_next where id = r.id;
        v_new := v_new || to_jsonb(v_next);
        v_next := v_next + 1;
    end loop;

    return jsonb_build_object('outcome', 'ok', 'event_date', v_date, 'new_weids', v_new,
      'rows', coalesce((
        select jsonb_agg(x order by x.weid)
        from (
            select we.weid,
                   we.first_name_snapshot as first_name,
                   we.surname_snapshot as surname,
                   we.entry_name,
                   we.wasra_number_snapshot as wasra,
                   we.target_type,
                   we.distance,
                   cm.fkcid,
                   cm.mcid,
                   (select ba.bay_number from public.bay_assignments ba where ba.weekly_entry_id = we.id and ba.detail_number = 1 limit 1) as d1,
                   (select ba.bay_number from public.bay_assignments ba where ba.weekly_entry_id = we.id and ba.detail_number = 2 limit 1) as d2,
                   (select ba.bay_number from public.bay_assignments ba where ba.weekly_entry_id = we.id and ba.detail_number = 3 limit 1) as d3,
                   (select ba.bay_number from public.bay_assignments ba where ba.weekly_entry_id = we.id and ba.detail_number = 4 limit 1) as d4
            from public.weekly_entries we
            left join public.class_mappings cm on cm.id = we.class_mapping_id
            where we.event_id = p_event_id
        ) x
    ), '[]'::jsonb));
end;
$function$;

-- function: export_weids
CREATE OR REPLACE FUNCTION public.export_weids(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_next integer;
    r record;
begin
    v_role := public.current_staff_role();
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised',
            'message', 'Only an administrator or organiser may export WEIDs.');
    end if;

    -- Late entries added on the night have no WEID until one is assigned.
    -- Give them the next free ones (same rule as the start list page) so the
    -- export is complete.
    perform pg_advisory_xact_lock(7770019);
    select coalesce(max(weid), 0) + 1 into v_next from public.weekly_entries;
    for r in
        select we.id
        from public.weekly_entries we
        join public.events ev on ev.id = we.event_id
        where we.weid is null and ev.event_date between p_from and p_to
        order by ev.event_date, we.id
    loop
        update public.weekly_entries set weid = v_next where id = r.id;
        v_next := v_next + 1;
    end loop;

    return jsonb_build_object('outcome', 'ok', 'rows', coalesce((
        select jsonb_agg(x order by x.event_date, x.weid)
        from (
            select we.weid,
                   ev.event_date,
                   we.wasra_number_snapshot as wasra,
                   coalesce(nullif(trim(concat_ws(' ', we.first_name_snapshot, we.surname_snapshot)), ''), we.entry_name) as name,
                   we.target_type,
                   we.distance,
                   case when we.championship_score_eligible then 'Y' else 'N' end as cscore,
                   we.entry_type,
                   we.source_ticket_number as booking_id,
                   cm.fkcid,
                   cm.mcid as fkmcid,
                   (select ba.bay_number from public.bay_assignments ba where ba.weekly_entry_id = we.id and ba.detail_number = 1 limit 1) as d1,
                   (select ba.bay_number from public.bay_assignments ba where ba.weekly_entry_id = we.id and ba.detail_number = 2 limit 1) as d2,
                   (select ba.bay_number from public.bay_assignments ba where ba.weekly_entry_id = we.id and ba.detail_number = 3 limit 1) as d3,
                   (select ba.bay_number from public.bay_assignments ba where ba.weekly_entry_id = we.id and ba.detail_number = 4 limit 1) as d4
            from public.weekly_entries we
            join public.events ev on ev.id = we.event_id
            left join public.class_mappings cm on cm.id = we.class_mapping_id
            where we.weid is not null
              and ev.event_date between p_from and p_to
        ) x
    ), '[]'::jsonb));
end;
$function$;

-- function: get_sign_in_report
CREATE OR REPLACE FUNCTION public.get_sign_in_report(p_event_id bigint)
 RETURNS TABLE(first_name text, surname text, fal text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
    if public.current_staff_role() <> 'admin' then
        raise exception 'Only an administrator may download the sign-in report'
            using errcode = '42501';
    end if;

    if p_event_id is null then
        raise exception 'Event ID is required'
            using errcode = '22023';
    end if;

    if not exists (
        select 1
        from public.events event_record
        where event_record.id = p_event_id
    ) then
        raise exception 'The selected event could not be found'
            using errcode = '22023';
    end if;

    return query
    select
        member_record.first_name,
        member_record.surname,
        coalesce(
            nullif(trim(member_record.firearms_authority), ''),
            nullif(trim(entry_record.firearms_authority_snapshot), ''),
            'Collect FAL'
        ) as fal
    from public.event_sign_ins sign_in_record
    join public.weekly_entries entry_record
      on entry_record.id = sign_in_record.weekly_entry_id
     and entry_record.event_id = sign_in_record.event_id
    join public.members member_record
      on member_record.id = sign_in_record.member_id
    where sign_in_record.event_id = p_event_id
      and sign_in_record.status in (
          'signed_in',
          'late_entry',
          'attendance_only'
      )
    order by
        member_record.surname,
        member_record.first_name;
end;
$function$;

-- function: get_wapol_attendance_report
CREATE OR REPLACE FUNCTION public.get_wapol_attendance_report(p_event_id bigint)
 RETURNS TABLE(report_type text, attendance_date date, first_name text, surname text, date_of_birth date, firearm_authority_number text, declaration_received text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
    if public.current_staff_role() <> 'admin' then
        raise exception 'Only an administrator may download the WA Police report'
            using errcode = '42501';
    end if;

    if p_event_id is null then
        raise exception 'Event ID is required'
            using errcode = '22023';
    end if;

    if not exists (
        select 1 from public.events event_record
        where event_record.id = p_event_id
    ) then
        raise exception 'The selected event could not be found'
            using errcode = '22023';
    end if;

    return query

    -- Registered members and late-entered members.
    select
        'Member'::text as report_type,
        event_record.event_date as attendance_date,
        member_record.first_name,
        member_record.surname,
        null::date as date_of_birth,
        coalesce(
            nullif(trim(member_record.firearms_authority), ''),
            nullif(trim(entry_record.firearms_authority_snapshot), ''),
            'Collect FAL'
        )::text as firearm_authority_number,
        ''::text as declaration_received
    from public.event_sign_ins sign_in_record
    join public.events event_record
      on event_record.id = sign_in_record.event_id
    join public.weekly_entries entry_record
      on entry_record.id = sign_in_record.weekly_entry_id
     and entry_record.event_id = sign_in_record.event_id
    join public.members member_record
      on member_record.id = sign_in_record.member_id
    where sign_in_record.event_id = p_event_id
      and sign_in_record.status in (
          'signed_in',
          'late_entry',
          'attendance_only'
      )

    union all

    -- Visitors. New visitor workflows link event_visitors to visitors.
    select
        'Visitor'::text as report_type,
        event_record.event_date as attendance_date,
        visitor_record.first_name,
        visitor_record.surname,
        case
            when nullif(trim(event_visit.firearms_authority), '') is null
                then event_visit.date_of_birth
            else null
        end as date_of_birth,
        coalesce(
            nullif(trim(event_visit.firearms_authority), ''),
            ''
        )::text as firearm_authority_number,
        case
            when event_visit.wapol_declaration_completed then 'Yes'
            else 'No'
        end::text as declaration_received
    from public.event_visitors event_visit
    join public.events event_record
      on event_record.id = event_visit.event_id
    join public.visitors visitor_record
      on visitor_record.id = event_visit.visitor_id
    where event_visit.event_id = p_event_id

    order by report_type, surname, first_name;
end;
$function$;

-- function: import_event
CREATE OR REPLACE FUNCTION public.import_event(p_event_date date, p_event_name text, p_entries jsonb, p_volunteers jsonb, p_is_test boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event public.events%rowtype;
    v_entry jsonb;
    v_volunteer jsonb;
    v_weekly_entry_id bigint;
    v_member_id bigint;
    v_class_mapping_id bigint;
    v_volunteer_member_id bigint;
    v_volunteer_entry_id bigint;
    v_entries integer := 0;
    v_bays integer := 0;
    v_volunteers integer := 0;
    v_unmatched integer := 0;
    v_sign_ins integer := 0;
    v_duplicate_entries integer := 0;
    v_source_ticket text;
    v_wasra integer;
    v_weid integer;
    v_detail integer;
    v_bay integer;
    v_volunteer_name text;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'Only an administrator or organiser may import an event.'
        );
    end if;

    if p_event_date is null then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Event date is required.');
    end if;

    if p_entries is null or jsonb_typeof(p_entries) <> 'array' or jsonb_array_length(p_entries) = 0 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'At least one event entry is required.');
    end if;

    if jsonb_array_length(p_entries) > 500 then
        return jsonb_build_object('outcome', 'import_too_large', 'message', 'A maximum of 500 entries may be imported.');
    end if;

    select * into v_event
    from public.events
    where event_date = p_event_date
    for update;

    if v_event.id is not null then
        select count(*) into v_sign_ins
        from public.event_sign_ins
        where event_id = v_event.id;

        if v_sign_ins > 0 then
            return jsonb_build_object(
                'outcome', 'event_has_sign_ins',
                'event_id', v_event.id,
                'event_date', v_event.event_date,
                'sign_in_count', v_sign_ins,
                'message', 'This event already has sign-ins and cannot be replaced.'
            );
        end if;

        if v_event.status in ('finalised', 'archived') then
            return jsonb_build_object(
                'outcome', 'event_locked',
                'event_id', v_event.id,
                'event_date', v_event.event_date,
                'message', 'A finalised or archived event cannot be replaced.'
            );
        end if;

        delete from public.volunteer_assignments where event_id = v_event.id;
        delete from public.weekly_entries where event_id = v_event.id;

        update public.events
        set name = coalesce(nullif(trim(p_event_name), ''), 'WASPS Weekly Event'),
            status = 'open',
            sign_in_open = true,
            is_test = p_is_test,
            updated_at = now()
        where id = v_event.id
        returning * into v_event;
    else
        insert into public.events(event_date, name, status, sign_in_open, is_test, created_by)
        values(
            p_event_date,
            coalesce(nullif(trim(p_event_name), ''), 'WASPS Weekly Event'),
            'open', true, p_is_test, (select auth.uid())
        )
        returning * into v_event;
    end if;

    for v_entry in select value from jsonb_array_elements(p_entries)
    loop
        begin
            v_wasra := nullif(v_entry ->> 'wasra_number', '')::integer;
        exception when invalid_text_representation then
            v_wasra := null;
        end;

        if v_wasra is null or v_wasra <= 0 then
            raise exception 'Invalid WASRA number in event import row: %', v_entry;
        end if;

        v_source_ticket := coalesce(
            nullif(v_entry ->> 'source_ticket_number', ''),
            'event-' || to_char(p_event_date, 'YYYYMMDD') || '-' || coalesce(v_entry ->> 'weid', v_wasra::text)
        );

        if exists (
            select 1 from public.weekly_entries
            where event_id = v_event.id and source_ticket_number = v_source_ticket
        ) then
            v_duplicate_entries := v_duplicate_entries + 1;
            continue;
        end if;

        begin
            v_weid := nullif(v_entry ->> 'weid', '')::integer;
        exception when invalid_text_representation or numeric_value_out_of_range then
            v_weid := null;
        end;

        select id into v_member_id
        from public.members
        where wasra_number = v_wasra and is_active = true
        limit 1;

        if v_member_id is null then
            v_unmatched := v_unmatched + 1;
        end if;

        select id into v_class_mapping_id
        from public.class_mappings
        where fkcid = nullif(v_entry ->> 'fkcid', '')::integer
          and mcid = nullif(v_entry ->> 'mcid', '')::integer
          and lower(distance) = lower(v_entry ->> 'distance')
        order by id
        limit 1;

        insert into public.weekly_entries(
            event_id, member_id, source_booking_id, source_ticket_number,
            entry_name, first_name_snapshot, surname_snapshot, wasra_number_snapshot,
            target_type, distance, class_mapping_id, shooting_class_snapshot, position,
            championship_score_eligible, entry_type, volunteer_preference,
            sharing_with_text, attendance_status, import_warning, weid
        )
        values(
            v_event.id,
            v_member_id,
            nullif(v_entry ->> 'source_booking_id', ''),
            v_source_ticket,
            trim(concat_ws(' ', v_entry ->> 'first_name', v_entry ->> 'surname')),
            nullif(v_entry ->> 'first_name', ''),
            nullif(v_entry ->> 'surname', ''),
            v_wasra,
            case when upper(v_entry ->> 'target_type') = 'E' then 'E' else 'P' end,
            v_entry ->> 'distance',
            v_class_mapping_id,
            nullif(v_entry ->> 'shooting_class', ''),
            nullif(v_entry ->> 'position', ''),
            coalesce((v_entry ->> 'championship_score_eligible')::boolean, false),
            case when p_is_test then 'historical' else 'booking' end,
            nullif(v_entry ->> 'volunteer_preference', ''),
            nullif(v_entry ->> 'sharing_with', ''),
            'expected',
            case when v_member_id is null then 'Member not matched by WASRA number' else null end,
            v_weid
        )
        returning id into v_weekly_entry_id;

        v_entries := v_entries + 1;

        for v_detail in 1..4 loop
            begin
                v_bay := nullif(v_entry ->> ('d' || v_detail::text), '')::integer;
            exception when invalid_text_representation then
                v_bay := null;
            end;

            if v_bay is not null then
                if v_bay < 1 or v_bay > 99 then
                    raise exception 'Invalid bay % for WASRA % detail %', v_bay, v_wasra, v_detail;
                end if;

                insert into public.bay_assignments(
                    weekly_entry_id, detail_number, bay_number, assignment_type
                ) values(v_weekly_entry_id, v_detail, v_bay, 'manual');
                v_bays := v_bays + 1;
            end if;
        end loop;
    end loop;

    if p_volunteers is not null and jsonb_typeof(p_volunteers) = 'array' then
        for v_volunteer in select value from jsonb_array_elements(p_volunteers)
        loop
            v_volunteer_name := trim(coalesce(v_volunteer ->> 'member_name', ''));
            if v_volunteer_name = '' then
                continue;
            end if;

            v_volunteer_member_id := null;
            v_volunteer_entry_id := null;

            select m.id, we.id
            into v_volunteer_member_id, v_volunteer_entry_id
            from public.members m
            left join public.weekly_entries we
              on we.event_id = v_event.id and we.member_id = m.id
            where lower(regexp_replace(concat_ws(' ', m.first_name, m.surname), '\\s+', ' ', 'g'))
                = lower(regexp_replace(v_volunteer_name, '\\s+', ' ', 'g'))
               or lower(regexp_replace(concat_ws(' ', coalesce(m.preferred_name, m.first_name), m.surname), '\\s+', ' ', 'g'))
                = lower(regexp_replace(v_volunteer_name, '\\s+', ' ', 'g'))
            order by we.id nulls last
            limit 1;

            if v_volunteer_member_id is null then
                raise exception 'Volunteer could not be matched: %', v_volunteer_name;
            end if;

            insert into public.volunteer_assignments(
                event_id, detail_number, role, member_id, weekly_entry_id
            ) values(
                v_event.id,
                (v_volunteer ->> 'detail_number')::integer,
                v_volunteer ->> 'role',
                v_volunteer_member_id,
                v_volunteer_entry_id
            );
            v_volunteers := v_volunteers + 1;
        end loop;
    end if;

    return jsonb_build_object(
        'outcome', 'event_imported',
        'message', 'Event assignments imported successfully.',
        'event_id', v_event.id,
        'event_date', v_event.event_date,
        'entries_imported', v_entries,
        'bay_assignments_imported', v_bays,
        'volunteers_imported', v_volunteers,
        'members_unmatched', v_unmatched,
        'duplicate_entries_skipped', v_duplicate_entries,
        'is_test', v_event.is_test
    );
end;
$function$;

-- function: link_member_account
CREATE OR REPLACE FUNCTION public.link_member_account(p_wasra text, p_surname text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_wasra integer;
    v_surname text := regexp_replace(trim(coalesce(p_surname, '')), '\s+', ' ', 'g');
    v_member public.members%rowtype;
    v_confirmed timestamptz;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in', 'message', 'Please sign in first.');
    end if;

    select email_confirmed_at into v_confirmed from auth.users where id = auth.uid();
    if v_confirmed is null then
        return jsonb_build_object('outcome', 'email_not_confirmed',
            'message', 'Confirm your email address first. Check your inbox for the confirmation link.');
    end if;

    if exists (select 1 from public.member_accounts where user_id = auth.uid()) then
        return jsonb_build_object('outcome', 'already_linked', 'message', 'Your login is already linked to a member.');
    end if;

    if coalesce(p_wasra, '') !~ '^\s*[0-9]{1,6}\s*$' then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Enter your WASRA number using digits only.');
    end if;
    v_wasra := trim(p_wasra)::integer;
    if v_wasra <= 0 or v_wasra >= 900000 or v_surname = '' then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Enter your WASRA number and surname.');
    end if;

    select * into v_member
    from public.members m
    where m.wasra_number = v_wasra
      and m.is_active = true
      and regexp_replace(lower(m.surname), '[^a-z]', '', 'g') = regexp_replace(lower(v_surname), '[^a-z]', '', 'g')
    order by m.id
    limit 1;

    if v_member.id is null then
        return jsonb_build_object('outcome', 'member_not_found',
            'message', 'We could not match that WASRA number and surname to a current member. Check your membership card.');
    end if;

    if exists (select 1 from public.member_portal_allowlist)
       and not exists (select 1 from public.member_portal_allowlist where wasra_number = v_wasra) then
        return jsonb_build_object('outcome', 'not_in_beta',
            'message', 'Member logins are in a trial with a few members. You can still enter at the normal entry page for now.');
    end if;

    begin
        insert into public.member_accounts(user_id, wasra_number, member_id)
        values (auth.uid(), v_wasra, v_member.id);
    exception when unique_violation then
        return jsonb_build_object('outcome', 'already_claimed',
            'message', 'That membership already has a login. Ask an organiser if this is a mistake.');
    end;

    return jsonb_build_object('outcome', 'linked', 'wasra_number', v_wasra,
        'first_name', v_member.first_name, 'surname', v_member.surname);
end;
$function$;

-- function: list_class_mappings
CREATE OR REPLACE FUNCTION public.list_class_mappings()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'Only an administrator or organiser may read class mappings.'
        );
    end if;

    return jsonb_build_object(
        'outcome', 'ok',
        'mappings', coalesce((
            select jsonb_agg(
                jsonb_build_object(
                    'source_shooting_class', source_shooting_class,
                    'shooting_class', shooting_class,
                    'distance', distance,
                    'fkcid', fkcid,
                    'mcid', mcid,
                    'is_active', is_active
                )
                order by id
            )
            from public.class_mappings
            where is_active is not false
        ), '[]'::jsonb)
    );
end;
$function$;

-- function: list_event_entries
CREATE OR REPLACE FUNCTION public.list_event_entries(p_event_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
    v_date date;
begin
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may do this.');
    end if;

    select event_date into v_date from public.events where id = p_event_id;
    if v_date is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;

    return jsonb_build_object('outcome', 'ok', 'event_date', v_date, 'entries', coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', s.id,
            'submitted_at', s.submitted_at,
            'is_visitor', s.is_visitor,
            'wasra_number', s.wasra_number,
            -- Visitors have no WASRA number; give each a stable temporary one
            -- (6 digits starting with 9, so it can never clash with a member).
            'effective_number', coalesce(s.wasra_number, 900000 + s.id),
            'first_name', s.first_name,
            'surname', s.surname,
            'target_type', s.target_type,
            'distance', s.distance,
            'shooting_class', s.shooting_class,
            'position', s.position,
            'volunteer_role', s.volunteer_role,
            'sharing_with', s.sharing_with
        ) order by s.id)
        from public.entry_submissions s
        where s.event_id = p_event_id
    ), '[]'::jsonb));
end;
$function$;

-- function: list_open_events
CREATE OR REPLACE FUNCTION public.list_open_events()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select coalesce(jsonb_agg(
        jsonb_build_object(
            'id', e.id,
            'event_date', e.event_date,
            'name', e.name,
            'start_time', e.start_time,
            'end_time', e.end_time
        ) order by e.event_date, e.id
    ), '[]'::jsonb)
    from public.events e
    where e.entries_open
      and e.event_date >= (now() at time zone 'Australia/Perth')::date
      and coalesce(e.calendar_status, '') not in ('cancelled', 'finalised')
      and coalesce(e.status, '') not in ('finalised', 'archived');
$function$;

-- function: list_recent_events
CREATE OR REPLACE FUNCTION public.list_recent_events()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_role text;
begin
    v_role := public.current_staff_role();
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Not allowed.');
    end if;
    return jsonb_build_object('outcome', 'ok', 'events', coalesce((
        select jsonb_agg(jsonb_build_object('id', e.id, 'event_date', e.event_date,
               'entries', (select count(*) from public.weekly_entries we where we.event_id = e.id))
               order by e.event_date desc)
        from (select * from public.events order by event_date desc limit 12) e
    ), '[]'::jsonb));
end;
$function$;

-- function: load_championship_scores
CREATE OR REPLACE FUNCTION public.load_championship_scores(p_season integer, p_rows jsonb, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
    v_count integer;
    v_last date;
begin
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may load scores.');
    end if;
    if p_season is null or p_season < 2000 or p_season > 2100 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Invalid season.');
    end if;
    if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'No scores were supplied.');
    end if;
    if jsonb_array_length(p_rows) > 20000 then
        return jsonb_build_object('outcome', 'import_too_large', 'message', 'Too many rows.');
    end if;

    delete from public.championship_scores where season = p_season;

    insert into public.championship_scores(season, wasra_number, member_name, class_name, distance, night, detail, score, inners, source_scid, weid)
    select p_season,
           (x ->> 'wasra')::integer,
           nullif(x ->> 'name', ''),
           x ->> 'class_name',
           x ->> 'distance',
           (x ->> 'night')::date,
           (x ->> 'detail')::integer,
           (x ->> 'score')::numeric,
           nullif(x ->> 'inners', '')::integer,
           nullif(x ->> 'scid', '')::integer,
           nullif(x ->> 'weid', '')::integer
    from jsonb_array_elements(p_rows) x
    on conflict do nothing;

    select count(*), max(night) into v_count, v_last from public.championship_scores where season = p_season;

    insert into public.championship_loads(season, loaded_by, row_count, last_night, note)
    values (p_season, auth.uid(), v_count, v_last, p_note);

    return jsonb_build_object('outcome', 'loaded', 'rows', v_count, 'last_night', v_last);
end;
$function$;

-- function: load_history_scores
CREATE OR REPLACE FUNCTION public.load_history_scores(p_rows jsonb, p_apply boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
    v_total integer;
    v_matched integer;
    v_new integer;
    v_changed integer;
    v_kept integer;
    v_unmatched jsonb;
begin
    if v_role is null or v_role <> 'admin' then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator may load score history.');
    end if;
    if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'No scores were supplied.');
    end if;
    if jsonb_array_length(p_rows) > 5000 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Send at most 5000 rows at a time.');
    end if;

    drop table if exists pg_temp._h;
    create temp table _h on commit drop as
    select distinct on (weid, detail) *
    from (
        select (x ->> 'weid')::integer as weid,
               (x ->> 'detail')::smallint as detail,
               round((x ->> 'score')::numeric, 2) as score,
               nullif(x ->> 'inners', '')::integer as inners,
               nullif(x ->> 'class_name', '') as class_name,
               nullif(lower(x ->> 'distance'), '') as distance
        from jsonb_array_elements(p_rows) x
    ) r
    where weid is not null and detail between 1 and 4 and score is not null and score >= 0 and score <= 1000
    order by weid, detail, score desc;

    alter table pg_temp._h add column entry_id bigint, add column event_id bigint, add column existing_source text, add column existing_score numeric;
    update pg_temp._h h set entry_id = we.id, event_id = we.event_id
    from public.weekly_entries we where we.weid = h.weid;
    update pg_temp._h h set existing_source = s.source, existing_score = s.score
    from public.scores s where s.weekly_entry_id = h.entry_id and s.detail = h.detail;

    select count(*) into v_total from pg_temp._h;
    select count(*) into v_matched from pg_temp._h where entry_id is not null;
    select count(*) into v_new from pg_temp._h where entry_id is not null and existing_source is null;
    select count(*) into v_changed from pg_temp._h where existing_source = 'access' and existing_score is distinct from score;
    select count(*) into v_kept from pg_temp._h where existing_source in ('meyton', 'manual');
    select coalesce(jsonb_agg(distinct weid), '[]'::jsonb) into v_unmatched from pg_temp._h where entry_id is null;

    if p_apply then
        update public.weekly_entries we
           set shooting_class_snapshot = coalesce(we.shooting_class_snapshot, h.class_name),
               distance = coalesce(nullif(we.distance, ''), h.distance)
        from (select distinct on (entry_id) entry_id, class_name, distance from pg_temp._h where entry_id is not null order by entry_id) h
        where we.id = h.entry_id and we.class_mapping_id is null
          and (we.shooting_class_snapshot is null or nullif(we.distance, '') is null);

        insert into public.scores(event_id, weekly_entry_id, detail, score, inners, source, entered_by)
        select event_id, entry_id, detail, score, inners, 'access', auth.uid()
        from pg_temp._h where entry_id is not null
        on conflict (weekly_entry_id, detail) do update
           set score = excluded.score, inners = excluded.inners, updated_at = now(), entered_by = excluded.entered_by
         where public.scores.source = 'access'
           and (public.scores.score is distinct from excluded.score or public.scores.inners is distinct from excluded.inners);
    end if;

    return jsonb_build_object('outcome', case when p_apply then 'loaded' else 'preview' end,
        'rows', v_total, 'matched', v_matched, 'new', v_new, 'changed', v_changed,
        'kept_app_scores', v_kept, 'unmatched_weids', v_unmatched);
end;
$function$;

-- function: member_portal_status
CREATE OR REPLACE FUNCTION public.member_portal_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_wasra integer;
    v_member public.members%rowtype;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;

    select wasra_number into v_wasra from public.member_accounts where user_id = auth.uid();
    if v_wasra is null then
        return jsonb_build_object('outcome', 'not_linked');
    end if;

    select * into v_member from public.members m where m.wasra_number = v_wasra order by m.id limit 1;
    return jsonb_build_object('outcome', 'linked', 'wasra_number', v_wasra,
        'first_name', coalesce(v_member.first_name, ''), 'surname', coalesce(v_member.surname, ''));
end;
$function$;

-- function: my_entries
CREATE OR REPLACE FUNCTION public.my_entries()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_wasra integer;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;
    select wasra_number into v_wasra from public.member_accounts where user_id = auth.uid();
    if v_wasra is null then
        return jsonb_build_object('outcome', 'ok', 'entries', '[]'::jsonb);
    end if;

    return jsonb_build_object('outcome', 'ok', 'entries', coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', s.id, 'event_date', e.event_date, 'shooting_class', s.shooting_class,
            'position', s.position, 'distance', s.distance, 'target_type', s.target_type,
            'entries_open', coalesce(e.entries_open, false)
        ) order by e.event_date)
        from public.entry_submissions s
        join public.events e on e.id = s.event_id
        where s.wasra_number = v_wasra and e.event_date >= current_date
    ), '[]'::jsonb));
end;
$function$;

-- function: my_scores
CREATE OR REPLACE FUNCTION public.my_scores()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_wasra integer;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;
    select wasra_number into v_wasra from public.member_accounts where user_id = auth.uid();
    if v_wasra is null then
        return jsonb_build_object('outcome', 'not_linked');
    end if;

    return jsonb_build_object('outcome', 'ok', 'wasra', v_wasra,
      'seasons', coalesce((select jsonb_agg(jsonb_build_object('season', season, 'starts_on', starts_on, 'ends_on', ends_on,
            'best_50m', best_50m, 'best_90m', best_90m) order by season) from public.score_seasons), '[]'::jsonb),
      'scores', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'event_date', d.event_date, 'distance', d.distance, 'class_name', d.class_name,
                 'target_type', d.target_type, 'eligible', d.eligible, 'detail', d.detail,
                 'score', d.score, 'inners', d.inners,
                 'field_avg', f.avg_score, 'field_best', f.best_score, 'field_n', f.n,
                 'place', f.place)
               order by d.event_date, d.detail)
        from public.score_details d
        left join lateral (
            select round(avg(o.score), 2) as avg_score, max(o.score) as best_score, count(*) as n,
                   1 + count(*) filter (where o.score > d.score) as place
            from public.score_details o
            where o.event_id = d.event_id and o.distance = d.distance
              and o.class_name = d.class_name and o.target_type = d.target_type
        ) f on true
        where d.wasra = v_wasra
      ), '[]'::jsonb));
end;
$function$;

-- function: next_visitor_number
CREATE OR REPLACE FUNCTION public.next_visitor_number()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_number bigint;
begin
    v_number := nextval('public.visitor_number_seq'::regclass);
    return 'V' || lpad(v_number::text, 5, '0');
end;
$function$;

-- function: next_weid
CREATE OR REPLACE FUNCTION public.next_weid(p_event_date date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_max integer;
    v_first integer;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'Only an administrator or organiser may look up the next WEID.'
        );
    end if;

    select max(we.weid) into v_max
    from public.weekly_entries we
    join public.events e on e.id = we.event_id
    where we.weid is not null
      and (p_event_date is null or e.event_date <> p_event_date);

    select min(we.weid) into v_first
    from public.weekly_entries we
    join public.events e on e.id = we.event_id
    where we.weid is not null
      and p_event_date is not null
      and e.event_date = p_event_date;

    return jsonb_build_object(
        'outcome', 'ok',
        'max_weid', v_max,
        'next_weid', case when v_max is null then null else v_max + 1 end,
        'event_first_weid', v_first
    );
end;
$function$;

-- function: process_member_import
CREATE OR REPLACE FUNCTION public.process_member_import()
 RETURNS TABLE(inserted_members integer, updated_members integer, rejected_rows integer, credentials_affected integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare vi integer:=0; vu integer:=0; vr integer:=0; vc integer:=0; n integer:=0;
begin
 if public.current_staff_role() not in ('admin','organiser') then raise exception 'Not authorised'; end if;
 update public.member_import_staging set import_status=null,import_message=null where processed_at is null;
 update public.member_import_staging set import_status='rejected',import_message='Invalid or missing WASRA number',processed_at=now()
 where processed_at is null and (nullif(trim(new_mem_id),'') is null or trim(new_mem_id)!~'^[0-9]+$' or length(trim(new_mem_id))>9 or (trim(new_mem_id)~'^[0-9]+$' and trim(new_mem_id)::bigint<=0));
 get diagnostics n=row_count; vr:=vr+n;
 with d as (select trim(new_mem_id) x from public.member_import_staging where processed_at is null group by trim(new_mem_id) having count(*)>1)
 update public.member_import_staging s set import_status='rejected',import_message='Duplicate WASRA number in import file',processed_at=now() from d where s.processed_at is null and trim(s.new_mem_id)=d.x;
 get diagnostics n=row_count; vr:=vr+n;
 select count(*)::int into vi from public.member_import_staging s where processed_at is null and not exists(select 1 from public.members m where m.wasra_number=trim(s.new_mem_id)::int);
 select count(*)::int into vu from public.member_import_staging s where processed_at is null and exists(select 1 from public.members m where m.wasra_number=trim(s.new_mem_id)::int);
 insert into public.members(wasra_number,first_name,surname,firearms_authority,firearms_authority_status,is_active,is_junior,can_be_official)
 select trim(new_mem_id)::int,coalesce(nullif(trim(first_name),''),nullif(split_part(trim(full_name),' ',1),''),'Unknown'),
 coalesce(nullif(trim(surname),''),nullif(trim(substring(trim(full_name) from length(split_part(trim(full_name),' ',1))+1)),''),'Unknown'),
 nullif(trim(fal),''),case when nullif(trim(fal),'') is null then 'collect' else 'recorded' end,true,false,true
 from public.member_import_staging where processed_at is null
 on conflict(wasra_number) do update set first_name=excluded.first_name,surname=excluded.surname,
 firearms_authority=coalesce(excluded.firearms_authority,public.members.firearms_authority),
 firearms_authority_status=case when coalesce(excluded.firearms_authority,public.members.firearms_authority) is null then 'collect' else 'recorded' end,is_active=true,updated_at=now();
 insert into public.member_credentials(member_id,credential_type,credential_value,is_active)
 select m.id,'wasra_card',m.wasra_number::text,true from public.members m join public.member_import_staging s on trim(s.new_mem_id)::int=m.wasra_number where s.processed_at is null
 on conflict(credential_value) do update set member_id=excluded.member_id,credential_type=excluded.credential_type,is_active=true;
 get diagnostics vc=row_count;
 update public.members set fixed_bay=... /* member numbers removed from this copy; see medical bay locks */;
 update public.members set can_be_official=false where wasra_number=... /* removed */;
 update public.member_import_staging set import_status='processed',import_message='Member and credential transferred',processed_at=now() where processed_at is null;
 return query select vi,vu,vr,vc;
end;$function$;

-- function: process_membership_review
CREATE OR REPLACE FUNCTION public.process_membership_review(p_membership_year text DEFAULT '2026/2027'::text)
 RETURNS TABLE(inserted_members integer, updated_members integer, membership_periods_affected integer, credentials_affected integer, rejected_rows integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_inserted integer := 0;
    v_updated integer := 0;
    v_periods integer := 0;
    v_credentials integer := 0;
    v_rejected integer := 0;
    v_count integer := 0;
begin
    if public.current_staff_role() not in ('admin', 'organiser') then
        raise exception 'Only an administrator or organiser may process membership reviews';
    end if;

    if nullif(trim(p_membership_year), '') is null then
        raise exception 'Membership year is required';
    end if;

    -- Reset only rows that have not previously been processed.
    update public.membership_review_staging
    set import_status = null,
        import_message = null
    where processed_at is null;

    -- Reject invalid membership numbers.
    update public.membership_review_staging
    set import_status = 'rejected',
        import_message = 'Invalid or missing member number',
        processed_at = now()
    where processed_at is null
      and (
          nullif(trim(member_number), '') is null
          or trim(member_number) !~ '^[0-9]+$'
          or length(trim(member_number)) > 9
          or (
              trim(member_number) ~ '^[0-9]+$'
              and cast(trim(member_number) as bigint) <= 0
          )
      );

    get diagnostics v_count = row_count;
    v_rejected := v_rejected + v_count;

    -- Reject duplicated member numbers in the staged CSV.
    with duplicates as (
        select trim(member_number) as member_number
        from public.membership_review_staging
        where processed_at is null
        group by trim(member_number)
        having count(*) > 1
    )
    update public.membership_review_staging staging
    set import_status = 'rejected',
        import_message = 'Duplicate member number in Membership Review CSV',
        processed_at = now()
    from duplicates
    where staging.processed_at is null
      and trim(staging.member_number) = duplicates.member_number;

    get diagnostics v_count = row_count;
    v_rejected := v_rejected + v_count;

    -- Reject missing names.
    update public.membership_review_staging
    set import_status = 'rejected',
        import_message = 'First name and surname are required',
        processed_at = now()
    where processed_at is null
      and (
          nullif(trim(first_name), '') is null
          or nullif(trim(surname), '') is null
      );

    get diagnostics v_count = row_count;
    v_rejected := v_rejected + v_count;

    -- Reject unexpected Renewed values.
    update public.membership_review_staging
    set import_status = 'rejected',
        import_message = 'Renewed must be Yes, No, or New',
        processed_at = now()
    where processed_at is null
      and lower(trim(coalesce(renewed, ''))) not in ('yes', 'no', 'new');

    get diagnostics v_count = row_count;
    v_rejected := v_rejected + v_count;

    -- Reject invalid Australian dates while allowing blanks.
    update public.membership_review_staging
    set import_status = 'rejected',
        import_message = 'Current entry date must be blank or DD/MM/YYYY',
        processed_at = now()
    where processed_at is null
      and nullif(trim(current_entry_date), '') is not null
      and trim(current_entry_date) !~ '^([0-2]?[0-9]|3[0-1])/([0]?[1-9]|1[0-2])/[0-9]{4}$';

    get diagnostics v_count = row_count;
    v_rejected := v_rejected + v_count;

    -- Reject rows marked Yes or New without a current membership type.
    update public.membership_review_staging
    set import_status = 'rejected',
        import_message = 'Current membership type is required for Yes and New records',
        processed_at = now()
    where processed_at is null
      and lower(trim(renewed)) in ('yes', 'new')
      and nullif(trim(current_membership), '') is null;

    get diagnostics v_count = row_count;
    v_rejected := v_rejected + v_count;

    select count(*)::integer
    into v_inserted
    from public.membership_review_staging staging
    where staging.processed_at is null
      and not exists (
          select 1
          from public.members member_record
          where member_record.wasra_number = cast(trim(staging.member_number) as integer)
      );

    select count(*)::integer
    into v_updated
    from public.membership_review_staging staging
    where staging.processed_at is null
      and exists (
          select 1
          from public.members member_record
          where member_record.wasra_number = cast(trim(staging.member_number) as integer)
      );

    -- Add missing members and update the membership details of existing members.
    -- Non-renewed members remain active so their card can be recognised.
    insert into public.members (
        wasra_number,
        first_name,
        surname,
        membership_type,
        firearms_authority_status,
        is_active,
        is_junior,
        can_be_official
    )
    select
        cast(trim(staging.member_number) as integer),
        trim(staging.first_name),
        trim(staging.surname),
        coalesce(
            nullif(trim(staging.current_membership), ''),
            nullif(trim(staging.previous_membership), '')
        ),
        'collect',
        true,
        lower(coalesce(
            nullif(trim(staging.current_membership), ''),
            nullif(trim(staging.previous_membership), ''),
            ''
        )) = 'junior',
        true
    from public.membership_review_staging staging
    where staging.processed_at is null
    on conflict (wasra_number) do update
    set first_name = excluded.first_name,
        surname = excluded.surname,
        membership_type = coalesce(excluded.membership_type, public.members.membership_type),
        is_active = true,
        is_junior = excluded.is_junior,
        updated_at = now();

    -- Create or reactivate the card credential for every valid staged member.
    insert into public.member_credentials (
        member_id,
        credential_type,
        credential_value,
        is_active
    )
    select
        member_record.id,
        'wasra_card',
        member_record.wasra_number::text,
        true
    from public.members member_record
    join public.membership_review_staging staging
      on member_record.wasra_number = cast(trim(staging.member_number) as integer)
    where staging.processed_at is null
    on conflict (credential_value) do update
    set member_id = excluded.member_id,
        credential_type = excluded.credential_type,
        is_active = true;

    get diagnostics v_credentials = row_count;

    -- Create or update the current membership-period record.
    insert into public.membership_periods (
        member_id,
        membership_year,
        membership_type,
        entry_date,
        renewal_status
    )
    select
        member_record.id,
        trim(p_membership_year),
        coalesce(
            nullif(trim(staging.current_membership), ''),
            nullif(trim(staging.previous_membership), '')
        ),
        case
            when nullif(trim(staging.current_entry_date), '') is null then null
            else to_date(trim(staging.current_entry_date), 'DD/MM/YYYY')
        end,
        case lower(trim(staging.renewed))
            when 'yes' then 'current'
            when 'new' then 'new_member'
            when 'no' then 'renewal_required'
        end
    from public.membership_review_staging staging
    join public.members member_record
      on member_record.wasra_number = cast(trim(staging.member_number) as integer)
    where staging.processed_at is null
    on conflict (member_id, membership_year) do update
    set membership_type = excluded.membership_type,
        entry_date = excluded.entry_date,
        renewal_status = excluded.renewal_status,
        updated_at = now();

    get diagnostics v_periods = row_count;

    update public.membership_review_staging
    set import_status = 'processed',
        import_message = case lower(trim(renewed))
            when 'yes' then 'Membership status set to current'
            when 'new' then 'Membership status set to new member'
            when 'no' then 'Membership status set to renewal required'
        end,
        processed_at = now()
    where processed_at is null;

    return query
    select v_inserted, v_updated, v_periods, v_credentials, v_rejected;
end;
$function$;

-- function: save_event_scores
CREATE OR REPLACE FUNCTION public.save_event_scores(p_event_id bigint, p_rows jsonb, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
    v_bad integer;
    v_added integer;
    v_changed integer;
begin
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may save scores.');
    end if;
    if p_source not in ('meyton', 'manual') then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Unknown score source.');
    end if;
    if not exists (select 1 from public.events where id = p_event_id) then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;
    if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'No scores were supplied.');
    end if;
    if jsonb_array_length(p_rows) > 1000 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Too many rows for one night.');
    end if;

    drop table if exists pg_temp._in;
    create temp table _in on commit drop as
    select (x ->> 'weekly_entry_id')::bigint as weekly_entry_id,
           (x ->> 'detail')::smallint as detail,
           round((x ->> 'score')::numeric, 2) as score,
           nullif(x ->> 'inners', '')::integer as inners,
           nullif(x ->> 'meyton_list', '') as meyton_list,
           nullif(x ->> 'shot_at', '')::timestamptz as shot_at
    from jsonb_array_elements(p_rows) x;

    -- Every row must be an entry of this event, a real detail and a sensible score.
    select count(*) into v_bad
    from pg_temp._in i
    left join public.weekly_entries we on we.id = i.weekly_entry_id and we.event_id = p_event_id
    where we.id is null or i.detail not between 1 and 4 or i.score is null or i.score < 0 or i.score > 1000;
    if v_bad > 0 then
        return jsonb_build_object('outcome', 'invalid_request',
            'message', v_bad || ' row(s) are not entries of this event or have an invalid detail or score. Nothing was saved.');
    end if;
    if exists (select 1 from pg_temp._in group by weekly_entry_id, detail having count(*) > 1) then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'The same entry and detail appears twice. Nothing was saved.');
    end if;

    select count(*) into v_changed from pg_temp._in i
    join public.scores s on s.weekly_entry_id = i.weekly_entry_id and s.detail = i.detail
    where s.score is distinct from i.score or s.inners is distinct from i.inners;
    select count(*) into v_added from pg_temp._in i
    where not exists (select 1 from public.scores s where s.weekly_entry_id = i.weekly_entry_id and s.detail = i.detail);

    insert into public.scores(event_id, weekly_entry_id, detail, score, inners, source, meyton_list, shot_at, entered_by)
    select p_event_id, weekly_entry_id, detail, score, inners, p_source, meyton_list, shot_at, auth.uid()
    from pg_temp._in
    on conflict (weekly_entry_id, detail) do update
       set score = excluded.score,
           inners = excluded.inners,
           source = excluded.source,
           meyton_list = coalesce(excluded.meyton_list, public.scores.meyton_list),
           shot_at = coalesce(excluded.shot_at, public.scores.shot_at),
           entered_by = excluded.entered_by,
           updated_at = now()
     where public.scores.score is distinct from excluded.score
        or public.scores.inners is distinct from excluded.inners;

    return jsonb_build_object('outcome', 'saved', 'added', v_added, 'changed', v_changed,
        'unchanged', jsonb_array_length(p_rows) - v_added - v_changed);
end;
$function$;

-- function: scan_member
CREATE OR REPLACE FUNCTION public.scan_member(p_scanned_value text, p_event_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_scan text;
    v_role text;
    v_event public.events%rowtype;
    v_member public.members%rowtype;
    v_entry public.weekly_entries%rowtype;
    v_existing public.event_sign_ins%rowtype;
    v_sign_in public.event_sign_ins%rowtype;
    v_membership_status text;
    v_firearms_display text;
    v_d1 smallint;
    v_d2 smallint;
    v_d3 smallint;
    v_d4 smallint;
    v_volunteer_role text;
    v_volunteer_detail text;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser', 'sign_in') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'This account is not authorised to record sign-ins.'
        );
    end if;

    v_scan := trim(coalesce(p_scanned_value, ''));

    if v_scan = '' then
        return jsonb_build_object(
            'outcome', 'invalid_scan',
            'message', 'No membership card value was received.'
        );
    end if;

    if p_event_id is not null then
        select * into v_event
        from public.events
        where id = p_event_id
          and status = 'open'
          and sign_in_open = true;
    else
        select * into v_event
        from public.events
        where status = 'open'
          and sign_in_open = true
        order by updated_at desc, id desc
        limit 1;
    end if;

    if v_event.id is null then
        return jsonb_build_object(
            'outcome', 'event_not_open',
            'message', 'No event is currently open for sign-in.'
        );
    end if;

    select m.* into v_member
    from public.member_credentials c
    join public.members m on m.id = c.member_id
    where c.credential_value = v_scan
      and c.is_active = true
      and m.is_active = true
    limit 1;

    if v_member.id is null and v_scan ~ '^[0-9]+$' then
        select * into v_member
        from public.members
        where wasra_number = cast(v_scan as integer)
          and is_active = true
        limit 1;
    end if;

    if v_member.id is null then
        return jsonb_build_object(
            'outcome', 'member_not_found',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'scanned_value', v_scan,
            'message', 'No active member was found for this card.'
        );
    end if;

    -- Membership and FAL status must be resolved before checking event entry.
    select renewal_status into v_membership_status
    from public.membership_periods
    where member_id = v_member.id
    order by membership_year desc, id desc
    limit 1;

    v_membership_status := coalesce(v_membership_status, 'unknown');

    v_firearms_display := case
        when v_member.firearms_authority_status = 'recorded'
          or nullif(trim(coalesce(v_member.firearms_authority, '')), '') is not null
            then 'Recorded'
        when v_member.firearms_authority_status = 'not_required'
            then 'Not required'
        else 'Collect FAL'
    end;

    select * into v_entry
    from public.weekly_entries
    where event_id = v_event.id
      and member_id = v_member.id
      and attendance_status <> 'withdrawn'
    order by id
    limit 1
    for update;

    if v_entry.id is null then
        return jsonb_build_object(
            'outcome', 'member_not_entered',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'member_id', v_member.id,
            'wasra_number', v_member.wasra_number,
            'competitor_name', concat_ws(' ',
                coalesce(nullif(v_member.preferred_name, ''), v_member.first_name),
                v_member.surname
            ),
            'membership_status', v_membership_status,
            'firearms_authority_display', v_firearms_display,
            'target_type', null,
            'distance', null,
            'shooting_class', null,
            'position', null,
            'd1', null,
            'd2', null,
            'd3', null,
            'd4', null,
            'volunteer_role', null,
            'volunteer_detail', null,
            'warning_code', case
                when v_firearms_display = 'Collect FAL' then 'collect_fal'
                when v_membership_status in ('renewal_required', 'not_member')
                    then 'membership_' || v_membership_status
                else null
            end,
            'message', case
                when v_membership_status = 'renewal_required'
                    then 'Member found, but not entered for this event. Membership renewal required.'
                when v_membership_status = 'not_member'
                    then 'Member found, but not entered for this event. Membership action required.'
                else 'Member found, but not entered for this event.'
            end
        );
    end if;

    perform pg_advisory_xact_lock(
        hashtextextended(v_event.id::text || ':' || v_entry.id::text, 0)
    );

    -- An event-entry snapshot can also satisfy the FAL check.
    if nullif(trim(coalesce(v_entry.firearms_authority_snapshot, '')), '') is not null then
        v_firearms_display := 'Recorded';
    end if;

    select * into v_existing
    from public.event_sign_ins
    where event_id = v_event.id
      and weekly_entry_id = v_entry.id
      and status in ('signed_in', 'attendance_only', 'late_entry', 'visitor')
    order by signed_in_at desc
    limit 1;

    select
        max(bay_number) filter (where detail_number = 1),
        max(bay_number) filter (where detail_number = 2),
        max(bay_number) filter (where detail_number = 3),
        max(bay_number) filter (where detail_number = 4)
    into v_d1, v_d2, v_d3, v_d4
    from public.bay_assignments
    where weekly_entry_id = v_entry.id;

    select
        string_agg(distinct role, ', ' order by role),
        string_agg(distinct 'D' || detail_number::text, ', ' order by 'D' || detail_number::text)
    into v_volunteer_role, v_volunteer_detail
    from public.volunteer_assignments
    where event_id = v_event.id
      and (weekly_entry_id = v_entry.id or member_id = v_member.id);

    if v_existing.id is not null then
        return jsonb_build_object(
            'outcome', 'already_signed_in',
            'message', 'Member is already signed in.',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'weekly_entry_id', v_entry.id,
            'member_id', v_member.id,
            'wasra_number', v_member.wasra_number,
            'competitor_name', concat_ws(' ', coalesce(nullif(v_member.preferred_name, ''), v_member.first_name), v_member.surname),
            'signed_in_at', v_existing.signed_in_at,
            'firearms_authority_display', v_firearms_display,
            'membership_status', v_membership_status,
            'target_type', v_entry.target_type,
            'distance', v_entry.distance,
            'shooting_class', v_entry.shooting_class_snapshot,
            'position', v_entry.position,
            'd1', v_d1, 'd2', v_d2, 'd3', v_d3, 'd4', v_d4,
            'volunteer_role', v_volunteer_role,
            'volunteer_detail', v_volunteer_detail
        );
    end if;

    insert into public.event_sign_ins(
        event_id, weekly_entry_id, member_id, status, scanned_value,
        signed_in_at, signed_in_by, warning_code
    )
    values(
        v_event.id, v_entry.id, v_member.id, 'signed_in', v_scan,
        now(), (select auth.uid()),
        case
            when v_firearms_display = 'Collect FAL' then 'collect_fal'
            when v_membership_status in ('renewal_required', 'not_member')
                then 'membership_' || v_membership_status
            else null
        end
    )
    returning * into v_sign_in;

    update public.weekly_entries
    set attendance_status = 'signed_in'
    where id = v_entry.id;

    return jsonb_build_object(
        'outcome', case when v_sign_in.warning_code is null then 'signed_in' else 'signed_in_with_warning' end,
        'message', case
            when v_sign_in.warning_code = 'collect_fal' then 'Signed in. Collect firearms authority details.'
            when v_sign_in.warning_code is not null then 'Signed in with a membership warning.'
            else 'Member signed in successfully.'
        end,
        'event_id', v_event.id,
        'event_date', v_event.event_date,
        'weekly_entry_id', v_entry.id,
        'sign_in_id', v_sign_in.id,
        'member_id', v_member.id,
        'wasra_number', v_member.wasra_number,
        'competitor_name', concat_ws(' ', coalesce(nullif(v_member.preferred_name, ''), v_member.first_name), v_member.surname),
        'signed_in_at', v_sign_in.signed_in_at,
        'warning_code', v_sign_in.warning_code,
        'firearms_authority_display', v_firearms_display,
        'membership_status', v_membership_status,
        'target_type', v_entry.target_type,
        'distance', v_entry.distance,
        'shooting_class', v_entry.shooting_class_snapshot,
        'position', v_entry.position,
        'd1', v_d1, 'd2', v_d2, 'd3', v_d3, 'd4', v_d4,
        'volunteer_role', v_volunteer_role,
        'volunteer_detail', v_volunteer_detail
    );
end;
$function$;

-- function: scan_member_batch
CREATE OR REPLACE FUNCTION public.scan_member_batch(p_scanned_values text[], p_event_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event public.events%rowtype;
    v_scan text;
    v_result jsonb;
    v_results jsonb := '[]'::jsonb;
    v_index integer := 0;
    v_total integer := 0;
    v_signed_in integer := 0;
    v_signed_in_with_warning integer := 0;
    v_already_signed_in integer := 0;
    v_member_not_entered integer := 0;
    v_member_not_found integer := 0;
    v_other integer := 0;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser', 'sign_in') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'This account is not authorised to record sign-ins.',
            'summary', jsonb_build_object(
                'total', 0,
                'signed_in', 0,
                'signed_in_with_warning', 0,
                'already_signed_in', 0,
                'member_not_entered', 0,
                'member_not_found', 0,
                'other', 0
            ),
            'results', '[]'::jsonb
        );
    end if;

    if p_scanned_values is null or coalesce(array_length(p_scanned_values, 1), 0) = 0 then
        return jsonb_build_object(
            'outcome', 'invalid_request',
            'message', 'At least one scanned value is required.',
            'summary', jsonb_build_object(
                'total', 0,
                'signed_in', 0,
                'signed_in_with_warning', 0,
                'already_signed_in', 0,
                'member_not_entered', 0,
                'member_not_found', 0,
                'other', 0
            ),
            'results', '[]'::jsonb
        );
    end if;

    -- Limit accidental oversized submissions from the user interface.
    if array_length(p_scanned_values, 1) > 250 then
        return jsonb_build_object(
            'outcome', 'batch_too_large',
            'message', 'A maximum of 250 scans may be processed in one batch.',
            'requested', array_length(p_scanned_values, 1),
            'results', '[]'::jsonb
        );
    end if;

    -- Resolve and validate one event before processing the batch.
    if p_event_id is not null then
        select * into v_event
        from public.events
        where id = p_event_id
          and status = 'open'
          and sign_in_open = true;
    else
        select * into v_event
        from public.events
        where status = 'open'
          and sign_in_open = true
        order by is_test desc, event_date desc, id desc
        limit 1;
    end if;

    if v_event.id is null then
        return jsonb_build_object(
            'outcome', 'event_not_open',
            'message', 'No event is currently open for sign-in.',
            'results', '[]'::jsonb
        );
    end if;

    foreach v_scan in array p_scanned_values
    loop
        v_index := v_index + 1;
        v_total := v_total + 1;

        -- A subtransaction means one bad item does not abort the entire batch.
        begin
            v_result := public.scan_member(v_scan, v_event.id);
        exception
            when others then
                v_result := jsonb_build_object(
                    'outcome', 'processing_error',
                    'message', 'This scan could not be processed.',
                    'database_error', sqlstate
                );
        end;

        v_result := jsonb_build_object(
            'index', v_index,
            'scanned_value', coalesce(v_scan, '')
        ) || coalesce(v_result, '{}'::jsonb);

        v_results := v_results || jsonb_build_array(v_result);

        case v_result ->> 'outcome'
            when 'signed_in' then
                v_signed_in := v_signed_in + 1;
            when 'signed_in_with_warning' then
                v_signed_in_with_warning := v_signed_in_with_warning + 1;
            when 'already_signed_in' then
                v_already_signed_in := v_already_signed_in + 1;
            when 'member_not_entered' then
                v_member_not_entered := v_member_not_entered + 1;
            when 'member_not_found' then
                v_member_not_found := v_member_not_found + 1;
            else
                v_other := v_other + 1;
        end case;
    end loop;

    return jsonb_build_object(
        'outcome', 'batch_completed',
        'message', 'Batch processing completed.',
        'event_id', v_event.id,
        'event_date', v_event.event_date,
        'summary', jsonb_build_object(
            'total', v_total,
            'signed_in', v_signed_in,
            'signed_in_with_warning', v_signed_in_with_warning,
            'already_signed_in', v_already_signed_in,
            'member_not_entered', v_member_not_entered,
            'member_not_found', v_member_not_found,
            'other', v_other
        ),
        'results', v_results
    );
end;
$function$;

-- function: score_class_name
CREATE OR REPLACE FUNCTION public.score_class_name(p_fkcid integer, p_snapshot text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
    select case
        when p_fkcid in (1, 7) then 'Sporter'
        when p_fkcid in (2, 8) then 'Modified'
        when p_fkcid in (3, 9) then 'F-Open'
        when p_fkcid in (14, 15) then 'Benchrest'
        else coalesce(nullif(trim(p_snapshot), ''), 'Unknown')
    end;
$function$;

-- function: score_events
CREATE OR REPLACE FUNCTION public.score_events()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;
    return jsonb_build_object('outcome', 'ok', 'events', coalesce((
        select jsonb_agg(jsonb_build_object('id', x.id, 'event_date', x.event_date, 'scores', x.n) order by x.event_date desc)
        from (
            select e.id, e.event_date, count(s.id) as n
            from public.events e join public.scores s on s.event_id = e.id
            group by e.id, e.event_date
        ) x
    ), '[]'::jsonb));
end;
$function$;

-- function: search_returning_visitors
CREATE OR REPLACE FUNCTION public.search_returning_visitors(p_search_text text, p_limit integer DEFAULT 20)
 RETURNS TABLE(visitor_id bigint, temporary_number text, first_name text, surname text, firearms_authority_status text, declaration_received boolean, last_visit_date date, visit_count bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_search text;
    v_limit integer;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser', 'sign_in') then
        raise exception 'This account is not authorised to search visitors'
            using errcode = '42501';
    end if;

    v_search := lower(trim(coalesce(p_search_text, '')));
    v_limit := greatest(1, least(coalesce(p_limit, 20), 50));

    if length(v_search) < 2 then
        raise exception 'Enter at least 2 characters or a visitor number'
            using errcode = '22023';
    end if;

    return query
    select
        visitor_record.id,
        visitor_record.temporary_number,
        visitor_record.first_name,
        visitor_record.surname,
        visitor_record.firearms_authority_status,
        visitor_record.declaration_received,
        max(event_record.event_date) as last_visit_date,
        count(event_visit.id)::bigint as visit_count
    from public.visitors visitor_record
    left join public.event_visitors event_visit
      on event_visit.visitor_id = visitor_record.id
    left join public.events event_record
      on event_record.id = event_visit.event_id
    where visitor_record.is_active = true
      and (
          lower(visitor_record.temporary_number) = v_search
          or lower(visitor_record.first_name) like '%' || v_search || '%'
          or lower(visitor_record.surname) like '%' || v_search || '%'
          or lower(concat_ws(' ', visitor_record.first_name, visitor_record.surname))
                like '%' || v_search || '%'
      )
    group by
        visitor_record.id,
        visitor_record.temporary_number,
        visitor_record.first_name,
        visitor_record.surname,
        visitor_record.firearms_authority_status,
        visitor_record.declaration_received
    order by
        case when lower(visitor_record.temporary_number) = v_search then 0 else 1 end,
        max(event_record.event_date) desc nulls last,
        visitor_record.surname,
        visitor_record.first_name
    limit v_limit;
end;
$function$;

-- function: season_standings
CREATE OR REPLACE FUNCTION public.season_standings(p_season integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_s public.score_seasons%rowtype;
    v_result jsonb;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;
    select * into v_s from public.score_seasons where season = p_season;
    if v_s.season is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'No season set up for ' || p_season || '.');
    end if;

    with counted as (
        select d.* from public.score_details d
        where d.event_date between v_s.starts_on and v_s.ends_on
          and d.eligible and d.wasra is not null
          and d.distance in ('50m', '90m')
          and (d.distance = '90m' or d.target_type = 'E')
    ),
    ranked as (
        select c.*, row_number() over (
            partition by wasra, class_name, distance
            order by score desc, coalesce(inners, 0) desc, event_date, detail) as pos
        from counted c
    ),
    best as (
        select wasra as wasra_number, class_name, distance, max(name) as display_name,
               count(*) as counted, sum(score) as total, coalesce(sum(inners), 0) as inners,
               array_agg(score order by score desc, event_date) as scores
        from ranked
        where (distance = '50m' and pos <= v_s.best_50m) or (distance = '90m' and pos <= v_s.best_90m)
        group by wasra, class_name, distance
    ),
    s50 as (
        select class_name, wasra_number, display_name, counted, total, scores,
               rank() over (partition by class_name order by total desc) as rnk
        from best where distance = '50m'
    ),
    s90 as (
        select class_name, wasra_number, display_name, counted, total, inners, scores,
               rank() over (partition by class_name order by total desc, inners desc) as rnk
        from best where distance = '90m'
    ),
    dual as (
        select a.class_name, a.wasra_number, a.display_name,
               a.counted as n50, b.counted as n90, a.total as total50, b.total as total90,
               b.inners, a.total + b.total as total,
               rank() over (partition by a.class_name order by a.total + b.total desc, b.inners desc) as rnk
        from s50 a join s90 b on a.wasra_number = b.wasra_number and a.class_name = b.class_name
    )
    select jsonb_build_object(
        'outcome', 'ok',
        'season', p_season,
        'starts_on', v_s.starts_on,
        'ends_on', v_s.ends_on,
        'best_50m', v_s.best_50m,
        'best_90m', v_s.best_90m,
        'last_night', (select max(event_date) from counted),
        'loaded_at', null,
        'standings_50m', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'counted', counted, 'total', total, 'scores', scores) order by class_name, rnk, display_name) from s50), '[]'::jsonb),
        'standings_90m', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'counted', counted, 'total', total, 'inners', inners, 'scores', scores) order by class_name, rnk, display_name) from s90), '[]'::jsonb),
        'standings_dual', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'n50', n50, 'n90', n90, 'total50', total50, 'total90', total90, 'inners', inners, 'total', total)
            order by class_name, rnk, display_name) from dual), '[]'::jsonb)
    ) into v_result;
    return v_result;
end;
$function$;

-- function: set_active_event
CREATE OR REPLACE FUNCTION public.set_active_event(p_event_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event public.events%rowtype;
begin
    v_role := public.current_staff_role();
    if v_role is null or v_role not in ('admin','organiser') then
        return jsonb_build_object('outcome','not_authorised','message','Only an administrator or organiser may select the active event.');
    end if;

    select * into v_event from public.events where id = p_event_id for update;
    if v_event.id is null then
        return jsonb_build_object('outcome','event_not_found','message','The selected event could not be found.');
    end if;
    if v_event.calendar_status in ('finalised','cancelled') then
        return jsonb_build_object('outcome','event_not_selectable','message','A finalised or cancelled event cannot be made active.');
    end if;

    update public.events set is_active_event = false where is_active_event = true;
    update public.events set is_active_event = true, updated_at = now() where id = v_event.id returning * into v_event;

    return jsonb_build_object(
        'outcome','active_event_selected','message','Active event selected.',
        'event_id',v_event.id,'event_date',v_event.event_date,'name',v_event.name,
        'calendar_status',v_event.calendar_status,'sign_in_open',v_event.sign_in_open
    );
end;
$function$;

-- function: set_entries_open
CREATE OR REPLACE FUNCTION public.set_entries_open(p_event_id bigint, p_open boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text := public.current_staff_role();
begin
    if v_role is null or v_role not in ('admin', 'organiser') then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may do this.');
    end if;

    update public.events set entries_open = coalesce(p_open, false), updated_at = now()
    where id = p_event_id;

    if not found then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;
    return jsonb_build_object('outcome', 'ok', 'entries_open', coalesce(p_open, false));
end;
$function$;

-- function: set_event_sign_in_state
CREATE OR REPLACE FUNCTION public.set_event_sign_in_state(p_event_id bigint, p_open boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event public.events%rowtype;
begin
    v_role := public.current_staff_role();
    if v_role is null or v_role not in ('admin','organiser') then
        return jsonb_build_object('outcome','not_authorised','message','Only an administrator or organiser may open or close sign-in.');
    end if;

    select * into v_event from public.events where id = p_event_id for update;
    if v_event.id is null then
        return jsonb_build_object('outcome','event_not_found','message','The selected event could not be found.');
    end if;
    if v_event.calendar_status in ('finalised','cancelled') then
        return jsonb_build_object('outcome','event_locked','message','A finalised or cancelled event cannot be reopened.');
    end if;

    if p_open then
        update public.events set is_active_event = false where is_active_event = true;
        update public.events
        set status='open',sign_in_open=true,calendar_status='open',is_active_event=true,
            opened_by=(select auth.uid()),opened_at=now(),closed_by=null,closed_at=null,updated_at=now()
        where id=v_event.id returning * into v_event;
    else
        update public.events
        set sign_in_open=false,calendar_status='closed',is_active_event=false,
            closed_by=(select auth.uid()),closed_at=now(),updated_at=now()
        where id=v_event.id returning * into v_event;
    end if;

    return jsonb_build_object(
        'outcome',case when p_open then 'event_opened' else 'event_closed' end,
        'message',case when p_open then 'Event sign-in opened.' else 'Event sign-in closed.' end,
        'event_id',v_event.id,'event_date',v_event.event_date,'name',v_event.name,
        'calendar_status',v_event.calendar_status,'sign_in_open',v_event.sign_in_open,
        'is_active_event',v_event.is_active_event
    );
end;
$function$;

-- function: set_updated_at
CREATE OR REPLACE FUNCTION public.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin new.updated_at=now(); return new; end; $function$;

-- function: sign_in_returning_visitor
CREATE OR REPLACE FUNCTION public.sign_in_returning_visitor(p_event_id bigint, p_visitor_id bigint, p_firearms_authority_status text DEFAULT NULL::text, p_firearms_authority text DEFAULT NULL::text, p_date_of_birth date DEFAULT NULL::date, p_declaration_received boolean DEFAULT NULL::boolean, p_host_member_id bigint DEFAULT NULL::bigint, p_assigned_bay integer DEFAULT NULL::integer, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event public.events%rowtype;
    v_visitor public.visitors%rowtype;
    v_existing_visit public.event_visitors%rowtype;
    v_event_visit public.event_visitors%rowtype;
    v_authority_status text;
    v_authority text;
    v_date_of_birth date;
    v_declaration_received boolean;
    v_host_name text;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser', 'sign_in') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'This account is not authorised to sign in visitors.'
        );
    end if;

    if p_event_id is null or p_visitor_id is null then
        return jsonb_build_object(
            'outcome', 'invalid_request',
            'message', 'Event ID and visitor ID are required.'
        );
    end if;

    select * into v_event
    from public.events
    where id = p_event_id
    for update;

    if v_event.id is null then
        return jsonb_build_object(
            'outcome', 'event_not_found',
            'message', 'The selected event could not be found.'
        );
    end if;

    if v_event.status <> 'open' or v_event.sign_in_open = false then
        return jsonb_build_object(
            'outcome', 'event_not_open',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'message', 'The selected event is not open for sign-in.'
        );
    end if;

    select * into v_visitor
    from public.visitors
    where id = p_visitor_id
      and is_active = true
    for update;

    if v_visitor.id is null then
        return jsonb_build_object(
            'outcome', 'visitor_not_found',
            'message', 'The selected active visitor could not be found.'
        );
    end if;

    perform pg_advisory_xact_lock(
        hashtextextended(v_event.id::text || ':visitor:' || v_visitor.id::text, 0)
    );

    select * into v_existing_visit
    from public.event_visitors
    where event_id = v_event.id
      and visitor_id = v_visitor.id
    order by signed_in_at desc
    limit 1;

    if v_existing_visit.id is not null then
        return jsonb_build_object(
            'outcome', 'visitor_already_signed_in',
            'message', 'This visitor is already signed in to the selected event.',
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'event_visitor_id', v_existing_visit.id,
            'visitor_id', v_visitor.id,
            'temporary_number', v_visitor.temporary_number,
            'visitor_name', concat_ws(' ', v_visitor.first_name, v_visitor.surname),
            'firearms_authority_status', v_existing_visit.firearms_authority_status,
            'assigned_bay', v_existing_visit.assigned_bay,
            'signed_in_at', v_existing_visit.signed_in_at
        );
    end if;

    -- Null parameters preserve the visitor profile's existing details.
    v_authority_status := lower(trim(coalesce(
        nullif(p_firearms_authority_status, ''),
        v_visitor.firearms_authority_status
    )));
    v_authority := coalesce(
        nullif(trim(coalesce(p_firearms_authority, '')), ''),
        nullif(trim(coalesce(v_visitor.firearms_authority, '')), '')
    );
    v_date_of_birth := coalesce(p_date_of_birth, v_visitor.date_of_birth);
    v_declaration_received := coalesce(
        p_declaration_received,
        v_visitor.declaration_received,
        false
    );

    if v_authority_status not in (
        'recorded', 'declaration', 'collect', 'not_required', 'unknown'
    ) then
        return jsonb_build_object(
            'outcome', 'invalid_authority_status',
            'message', 'Invalid firearm authority status.'
        );
    end if;

    if v_authority_status = 'recorded' and v_authority is null then
        return jsonb_build_object(
            'outcome', 'firearms_authority_required',
            'message', 'Enter the firearm authority number.'
        );
    end if;

    if v_authority_status = 'declaration' and v_date_of_birth is null then
        return jsonb_build_object(
            'outcome', 'date_of_birth_required',
            'message', 'Date of birth is required when using a declaration.'
        );
    end if;

    if v_authority_status = 'declaration' and not v_declaration_received then
        return jsonb_build_object(
            'outcome', 'declaration_required',
            'message', 'Confirm that the visitor declaration was received.'
        );
    end if;

    if v_date_of_birth is not null and v_date_of_birth >= current_date then
        return jsonb_build_object(
            'outcome', 'invalid_date_of_birth',
            'message', 'Enter a valid visitor date of birth.'
        );
    end if;

    if p_assigned_bay is not null and (p_assigned_bay < 1 or p_assigned_bay > 99) then
        return jsonb_build_object(
            'outcome', 'invalid_bay',
            'bay_number', p_assigned_bay,
            'message', 'The assigned bay must be between 1 and 99.'
        );
    end if;

    if p_host_member_id is not null then
        select concat_ws(
            ' ',
            coalesce(nullif(member_record.preferred_name, ''), member_record.first_name),
            member_record.surname
        )
        into v_host_name
        from public.members member_record
        where member_record.id = p_host_member_id
          and member_record.is_active = true;

        if v_host_name is null then
            return jsonb_build_object(
                'outcome', 'host_member_not_found',
                'message', 'The selected host member could not be found.'
            );
        end if;
    end if;

    -- Update the reusable profile with the latest validated details.
    update public.visitors
    set firearms_authority_status = v_authority_status,
        firearms_authority = case
            when v_authority_status = 'recorded' then v_authority
            else null
        end,
        date_of_birth = case
            when v_authority_status = 'declaration' then v_date_of_birth
            else date_of_birth
        end,
        declaration_received = case
            when v_authority_status = 'declaration' then v_declaration_received
            else false
        end,
        notes = coalesce(nullif(trim(coalesce(p_notes, '')), ''), notes),
        updated_at = now()
    where id = v_visitor.id
    returning * into v_visitor;

    insert into public.event_visitors (
        event_id,
        visitor_id,
        full_name,
        date_of_birth,
        firearms_authority,
        firearms_authority_status,
        wapol_declaration_completed,
        host_member_id,
        assigned_bay,
        signed_in_at,
        signed_in_by,
        notes
    )
    values (
        v_event.id,
        v_visitor.id,
        concat_ws(' ', v_visitor.first_name, v_visitor.surname),
        case when v_authority_status = 'declaration' then v_date_of_birth else null end,
        case when v_authority_status = 'recorded' then v_authority else null end,
        v_authority_status,
        case when v_authority_status = 'declaration' then v_declaration_received else false end,
        p_host_member_id,
        p_assigned_bay,
        now(),
        (select auth.uid()),
        nullif(trim(coalesce(p_notes, '')), '')
    )
    returning * into v_event_visit;

    return jsonb_build_object(
        'outcome', case
            when v_authority_status in ('collect', 'unknown')
                then 'returning_visitor_signed_in_with_warning'
            else 'returning_visitor_signed_in'
        end,
        'message', case
            when v_authority_status = 'recorded'
                then 'Returning visitor signed in successfully.'
            when v_authority_status = 'declaration'
                then 'Returning visitor signed in with declaration recorded.'
            when v_authority_status = 'collect'
                then 'Returning visitor signed in. Collect firearm authority details.'
            when v_authority_status = 'not_required'
                then 'Returning visitor signed in successfully.'
            else 'Returning visitor signed in with an authority-status warning.'
        end,
        'event_id', v_event.id,
        'event_date', v_event.event_date,
        'event_visitor_id', v_event_visit.id,
        'visitor_id', v_visitor.id,
        'temporary_number', v_visitor.temporary_number,
        'first_name', v_visitor.first_name,
        'surname', v_visitor.surname,
        'visitor_name', concat_ws(' ', v_visitor.first_name, v_visitor.surname),
        'firearms_authority_status', v_authority_status,
        'declaration_received',
            case when v_authority_status = 'declaration'
                then v_declaration_received else false end,
        'assigned_bay', v_event_visit.assigned_bay,
        'host_member_id', p_host_member_id,
        'host_member_name', v_host_name,
        'signed_in_at', v_event_visit.signed_in_at
    );
end;
$function$;

-- function: submit_entry
CREATE OR REPLACE FUNCTION public.submit_entry(p_event_id bigint, p_is_visitor boolean, p_wasra text, p_first_name text, p_surname text, p_target_type text, p_distance text, p_shooting_class text, p_position text, p_volunteer_role text DEFAULT NULL::text, p_sharing_with text DEFAULT NULL::text, p_website text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_event public.events%rowtype;
    v_member public.members%rowtype;
    v_first text := regexp_replace(trim(coalesce(p_first_name, '')), '\s+', ' ', 'g');
    v_surname text := regexp_replace(trim(coalesce(p_surname, '')), '\s+', ' ', 'g');
    v_wasra integer;
    v_class text;
    v_distance text;
    v_position text;
    v_role text;
    v_sharing text := nullif(left(regexp_replace(trim(coalesce(p_sharing_with, '')), '\s+', ' ', 'g'), 120), '');
    v_id bigint;
    v_recent integer;
    v_total integer;
begin
    -- Honeypot: look successful to a bot, save nothing.
    if nullif(trim(coalesce(p_website, '')), '') is not null then
        return jsonb_build_object('outcome', 'entry_received', 'message', 'Entry received.');
    end if;

    select * into v_event from public.events where id = p_event_id;

    if v_event.id is null
       or not v_event.entries_open
       or v_event.event_date < (now() at time zone 'Australia/Perth')::date
       or coalesce(v_event.calendar_status, '') in ('cancelled', 'finalised')
       or coalesce(v_event.status, '') in ('finalised', 'archived') then
        return jsonb_build_object('outcome', 'entries_closed',
            'message', 'Entries are not open for that event.');
    end if;

    -- Throttle: a flood of entries in one minute, or a runaway total, is refused.
    select count(*) into v_recent from public.entry_submissions where submitted_at > now() - interval '1 minute';
    if v_recent >= 30 then
        return jsonb_build_object('outcome', 'too_busy',
            'message', 'Too many entries at once. Please wait a minute and try again.');
    end if;
    select count(*) into v_total from public.entry_submissions where event_id = p_event_id;
    if v_total >= 250 then
        return jsonb_build_object('outcome', 'entries_full',
            'message', 'This event is full. Please contact an organiser.');
    end if;

    -- Choices must be exactly what the form offers.
    if p_target_type not in ('Electronic', 'Paper') then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Choose Electronic or Paper.');
    end if;

    select c.source_shooting_class, c.distance
    into v_class, v_distance
    from public.class_mappings c
    where c.is_active is not false
      and c.source_shooting_class = p_shooting_class
      and lower(c.distance) = lower(coalesce(p_distance, ''))
    order by c.id
    limit 1;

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

    v_role := nullif(trim(coalesce(p_volunteer_role, '')), '');
    if v_role is not null and v_role not in ('Range Officer', 'Trainee Range Officer', 'Visitor Assistant') then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Choose a volunteer role from the list.');
    end if;

    -- Who is entering.
    if coalesce(p_is_visitor, false) then
        if v_first = '' or v_surname = '' then
            return jsonb_build_object('outcome', 'invalid_request', 'message', 'First name and surname are required.');
        end if;
        if v_first !~ '^[A-Za-z\u00C0-\u024F][A-Za-z\u00C0-\u024F ''.-]{0,59}$' or v_surname !~ '^[A-Za-z\u00C0-\u024F][A-Za-z\u00C0-\u024F ''.-]{0,59}$' then
            return jsonb_build_object('outcome', 'invalid_request',
                'message', 'Names can only use letters, spaces, hyphens, apostrophes and full stops.');
        end if;
    else
        if coalesce(p_wasra, '') !~ '^\s*[0-9]{1,6}\s*$' then
            return jsonb_build_object('outcome', 'invalid_request', 'message', 'Enter your WASRA number using digits only.');
        end if;
        v_wasra := trim(p_wasra)::integer;
        if v_wasra <= 0 or v_wasra >= 900000 then
            return jsonb_build_object('outcome', 'invalid_request', 'message', 'Enter your WASRA number using digits only.');
        end if;
        if v_surname = '' then
            return jsonb_build_object('outcome', 'invalid_request', 'message', 'Surname is required.');
        end if;

        select * into v_member
        from public.members m
        where m.wasra_number = v_wasra
          and m.is_active = true
          and regexp_replace(lower(m.surname), '[^a-z]', '', 'g') = regexp_replace(lower(v_surname), '[^a-z]', '', 'g')
        order by m.id
        limit 1;

        if v_member.id is null then
            return jsonb_build_object('outcome', 'member_not_found',
                'message', 'We could not match that WASRA number and surname to a current member. Check your membership card, or choose Visitor.');
        end if;

        -- Use the name on the membership record.
        v_first := v_member.first_name;
        v_surname := v_member.surname;
    end if;

    begin
        insert into public.entry_submissions(
            event_id, member_id, wasra_number, is_visitor, first_name, surname,
            target_type, distance, shooting_class, position, volunteer_role, sharing_with
        ) values (
            p_event_id, v_member.id, v_wasra, coalesce(p_is_visitor, false), v_first, v_surname,
            p_target_type, v_distance, v_class, v_position, v_role, v_sharing
        )
        returning id into v_id;
    exception when unique_violation then
        return jsonb_build_object('outcome', 'already_entered',
            'message', 'You are already entered in this event. Contact an organiser if something needs changing.');
    end;

    return jsonb_build_object(
        'outcome', 'entry_received',
        'entry_id', v_id,
        'name', v_first || ' ' || v_surname,
        'event_date', v_event.event_date,
        'message', 'Entry received.'
    );
end;
$function$;

-- function: submit_member_entry
CREATE OR REPLACE FUNCTION public.submit_member_entry(p_event_id bigint, p_target_type text, p_distance text, p_shooting_class text, p_position text, p_volunteer_role text DEFAULT NULL::text, p_sharing_with text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_wasra integer;
    v_surname text;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in', 'message', 'Please sign in first.');
    end if;

    select ma.wasra_number, m.surname into v_wasra, v_surname
    from public.member_accounts ma
    left join public.members m on m.wasra_number = ma.wasra_number and m.is_active = true
    where ma.user_id = auth.uid()
    order by m.id
    limit 1;

    if v_wasra is null then
        return jsonb_build_object('outcome', 'not_linked', 'message', 'Link your membership first.');
    end if;
    if v_surname is null then
        return jsonb_build_object('outcome', 'member_not_found', 'message', 'Your membership is not current. Contact an organiser.');
    end if;

    return public.submit_entry(
        p_event_id, false, v_wasra::text, '', v_surname,
        p_target_type, p_distance, p_shooting_class, p_position,
        p_volunteer_role, p_sharing_with, null
    );
end;
$function$;

-- function: undo_sign_in
CREATE OR REPLACE FUNCTION public.undo_sign_in(p_sign_in_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_sign_in public.event_sign_ins%rowtype;
    v_event public.events%rowtype;
    v_entry public.weekly_entries%rowtype;
    v_member public.members%rowtype;
begin
    v_role := public.current_staff_role();

    if v_role is null or v_role not in ('admin', 'organiser', 'sign_in') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'This account is not authorised to undo sign-ins.'
        );
    end if;

    if p_sign_in_id is null then
        return jsonb_build_object(
            'outcome', 'invalid_request',
            'message', 'A sign-in ID is required.'
        );
    end if;

    select * into v_sign_in
    from public.event_sign_ins
    where id = p_sign_in_id
    for update;

    if v_sign_in.id is null then
        return jsonb_build_object(
            'outcome', 'sign_in_not_found',
            'sign_in_id', p_sign_in_id,
            'message', 'The sign-in record could not be found.'
        );
    end if;

    select * into v_event
    from public.events
    where id = v_sign_in.event_id;

    if v_event.id is null then
        return jsonb_build_object(
            'outcome', 'event_not_found',
            'sign_in_id', p_sign_in_id,
            'message', 'The event linked to this sign-in could not be found.'
        );
    end if;

    if v_event.status <> 'open' or v_event.sign_in_open = false then
        return jsonb_build_object(
            'outcome', 'event_not_open',
            'sign_in_id', p_sign_in_id,
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'message', 'This event is not open for sign-in changes.'
        );
    end if;

    if v_sign_in.weekly_entry_id is null then
        return jsonb_build_object(
            'outcome', 'not_weekly_entry_sign_in',
            'sign_in_id', p_sign_in_id,
            'message', 'This record is not linked to a weekly entry.'
        );
    end if;

    select * into v_entry
    from public.weekly_entries
    where id = v_sign_in.weekly_entry_id
      and event_id = v_sign_in.event_id
    for update;

    if v_entry.id is null then
        return jsonb_build_object(
            'outcome', 'weekly_entry_not_found',
            'sign_in_id', p_sign_in_id,
            'message', 'The weekly entry linked to this sign-in could not be found.'
        );
    end if;

    perform pg_advisory_xact_lock(
        hashtextextended(v_event.id::text || ':' || v_entry.id::text, 0)
    );

    if v_sign_in.member_id is not null then
        select * into v_member
        from public.members
        where id = v_sign_in.member_id;
    end if;

    delete from public.event_sign_ins
    where id = v_sign_in.id;

    update public.weekly_entries
    set attendance_status = 'expected'
    where id = v_entry.id;

    return jsonb_build_object(
        'outcome', 'sign_in_undone',
        'message', 'The sign-in was undone successfully.',
        'sign_in_id', v_sign_in.id,
        'event_id', v_event.id,
        'event_date', v_event.event_date,
        'weekly_entry_id', v_entry.id,
        'member_id', v_sign_in.member_id,
        'wasra_number', coalesce(v_member.wasra_number, v_entry.wasra_number_snapshot),
        'competitor_name', coalesce(
            nullif(
                concat_ws(
                    ' ',
                    coalesce(nullif(v_member.preferred_name, ''), v_member.first_name),
                    v_member.surname
                ),
                ''
            ),
            v_entry.entry_name
        ),
        'previous_status', v_sign_in.status,
        'previous_signed_in_at', v_sign_in.signed_in_at,
        'attendance_status', 'expected'
    );
end;
$function$;

-- function: undo_visitor_sign_in
CREATE OR REPLACE FUNCTION public.undo_visitor_sign_in(p_event_visitor_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_role text;
    v_event_visit public.event_visitors%rowtype;
    v_event public.events%rowtype;
    v_visitor public.visitors%rowtype;
    v_host_name text;
begin
    v_role := public.current_staff_role();

    if v_role is null
       or v_role not in ('admin', 'organiser', 'sign_in') then
        return jsonb_build_object(
            'outcome', 'not_authorised',
            'message', 'This account is not authorised to undo visitor sign-ins.'
        );
    end if;

    if p_event_visitor_id is null then
        return jsonb_build_object(
            'outcome', 'invalid_request',
            'message', 'An event visitor ID is required.'
        );
    end if;

    select *
    into v_event_visit
    from public.event_visitors
    where id = p_event_visitor_id
    for update;

    if v_event_visit.id is null then
        return jsonb_build_object(
            'outcome', 'visitor_sign_in_not_found',
            'event_visitor_id', p_event_visitor_id,
            'message', 'The visitor sign-in record could not be found.'
        );
    end if;

    select *
    into v_event
    from public.events
    where id = v_event_visit.event_id
    for update;

    if v_event.id is null then
        return jsonb_build_object(
            'outcome', 'event_not_found',
            'event_visitor_id', v_event_visit.id,
            'message', 'The event linked to this visitor sign-in could not be found.'
        );
    end if;

    if v_event.status <> 'open'
       or v_event.sign_in_open = false then
        return jsonb_build_object(
            'outcome', 'event_not_open',
            'event_visitor_id', v_event_visit.id,
            'event_id', v_event.id,
            'event_date', v_event.event_date,
            'message', 'This event is not open for visitor sign-in changes.'
        );
    end if;

    if v_event_visit.visitor_id is null then
        return jsonb_build_object(
            'outcome', 'visitor_profile_not_linked',
            'event_visitor_id', v_event_visit.id,
            'event_id', v_event.id,
            'message', 'This attendance record is not linked to a permanent visitor profile.'
        );
    end if;

    select *
    into v_visitor
    from public.visitors
    where id = v_event_visit.visitor_id
    for update;

    if v_visitor.id is null then
        return jsonb_build_object(
            'outcome', 'visitor_profile_not_found',
            'event_visitor_id', v_event_visit.id,
            'visitor_id', v_event_visit.visitor_id,
            'message', 'The permanent visitor profile could not be found.'
        );
    end if;

    perform pg_advisory_xact_lock(
        hashtextextended(
            v_event.id::text || ':visitor:' || v_visitor.id::text,
            0
        )
    );

    if v_event_visit.host_member_id is not null then
        select concat_ws(
            ' ',
            coalesce(
                nullif(member_record.preferred_name, ''),
                member_record.first_name
            ),
            member_record.surname
        )
        into v_host_name
        from public.members member_record
        where member_record.id = v_event_visit.host_member_id;
    end if;

    -- Delete only this event attendance. The row in public.visitors is retained.
    delete from public.event_visitors
    where id = v_event_visit.id;

    return jsonb_build_object(
        'outcome', 'visitor_sign_in_undone',
        'message', 'The visitor sign-in was undone. The visitor profile was retained.',
        'event_visitor_id', v_event_visit.id,
        'event_id', v_event.id,
        'event_date', v_event.event_date,
        'visitor_id', v_visitor.id,
        'temporary_number', v_visitor.temporary_number,
        'first_name', v_visitor.first_name,
        'surname', v_visitor.surname,
        'visitor_name', concat_ws(
            ' ',
            v_visitor.first_name,
            v_visitor.surname
        ),
        'previous_signed_in_at', v_event_visit.signed_in_at,
        'previous_authority_status',
            v_event_visit.firearms_authority_status,
        'previous_assigned_bay', v_event_visit.assigned_bay,
        'host_member_id', v_event_visit.host_member_id,
        'host_member_name', v_host_name,
        'visitor_profile_retained', true
    );
end;
$function$;

-- function: weekly_results
CREATE OR REPLACE FUNCTION public.weekly_results(p_event_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;
    return jsonb_build_object('outcome', 'ok',
      'event_date', (select event_date from public.events where id = p_event_id),
      'rows', coalesce((
        select jsonb_agg(r order by r.distance, r.class_name, r.best desc, r.name)
        from (
            select d.weekly_entry_id, d.wasra, d.name, d.distance, d.class_name, d.target_type, d.position,
                   (d.eligible and (d.distance <> '50m' or d.target_type = 'E')) as championship,
                   jsonb_object_agg(d.detail::text, jsonb_build_object('score', d.score, 'inners', d.inners)) as details,
                   array_agg(d.score order by d.score desc, coalesce(d.inners, 0) desc) as ordered,
                   max(d.score) as best,
                   sum(d.score) as total,
                   count(*) as shot
            from public.score_details d
            where d.event_id = p_event_id
            group by d.weekly_entry_id, d.wasra, d.name, d.distance, d.class_name, d.target_type, d.position, d.eligible
        ) r
      ), '[]'::jsonb));
end;
$function$;

-- policy: bay_assignments.bay_assignments_organiser_all
create policy bay_assignments_organiser_all on public.bay_assignments as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: bay_assignments.bay_assignments_staff_read
create policy bay_assignments_staff_read on public.bay_assignments as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: class_mappings.class_mappings_organiser_all
create policy class_mappings_organiser_all on public.class_mappings as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: class_mappings.class_mappings_staff_read
create policy class_mappings_staff_read on public.class_mappings as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: clubs.Allow authenticated read clubs
create policy Allow authenticated read clubs on public.clubs as PERMISSIVE for SELECT to authenticated using (true);

-- policy: event_sign_ins.event_sign_ins_staff_read
create policy event_sign_ins_staff_read on public.event_sign_ins as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: event_sign_ins.signins_write
create policy signins_write on public.event_sign_ins as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text, 'sign_in'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text, 'sign_in'::text])));

-- policy: event_visitors.event_visitors_staff_read
create policy event_visitors_staff_read on public.event_visitors as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: event_visitors.visitors_write
create policy visitors_write on public.event_visitors as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text, 'sign_in'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text, 'sign_in'::text])));

-- policy: events.events_organiser_all
create policy events_organiser_all on public.events as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: events.events_staff_read
create policy events_staff_read on public.events as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: import_batches.import_batches_organiser_all
create policy import_batches_organiser_all on public.import_batches as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: import_batches.import_batches_staff_read
create policy import_batches_staff_read on public.import_batches as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: import_column_mappings.import_column_mappings_organiser_all
create policy import_column_mappings_organiser_all on public.import_column_mappings as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: import_column_mappings.import_column_mappings_staff_read
create policy import_column_mappings_staff_read on public.import_column_mappings as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: import_issues.import_issues_organiser_all
create policy import_issues_organiser_all on public.import_issues as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: import_issues.import_issues_staff_read
create policy import_issues_staff_read on public.import_issues as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: member_credentials.member_credentials_organiser_all
create policy member_credentials_organiser_all on public.member_credentials as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: member_credentials.member_credentials_staff_read
create policy member_credentials_staff_read on public.member_credentials as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: member_import_staging.member_staging_organiser_manage
create policy member_staging_organiser_manage on public.member_import_staging as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: member_import_staging.member_staging_staff_read
create policy member_staging_staff_read on public.member_import_staging as PERMISSIVE for SELECT to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: members.members_organiser_all
create policy members_organiser_all on public.members as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: members.members_staff_read
create policy members_staff_read on public.members as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: membership_periods.membership_periods_organiser_all
create policy membership_periods_organiser_all on public.membership_periods as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: membership_periods.membership_periods_staff_read
create policy membership_periods_staff_read on public.membership_periods as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: user_profiles.profiles_admin_all
create policy profiles_admin_all on public.user_profiles as PERMISSIVE for ALL to authenticated using ((current_staff_role() = 'admin'::text)) with check ((current_staff_role() = 'admin'::text));

-- policy: user_profiles.profiles_self_read
create policy profiles_self_read on public.user_profiles as PERMISSIVE for SELECT to authenticated using (((user_id = ( SELECT auth.uid() AS uid)) OR (current_staff_role() = 'admin'::text)));

-- policy: visitors.visitors_admin_manage
create policy visitors_admin_manage on public.visitors as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: visitors.visitors_admin_read
create policy visitors_admin_read on public.visitors as PERMISSIVE for SELECT to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: volunteer_assignments.volunteer_assignments_organiser_all
create policy volunteer_assignments_organiser_all on public.volunteer_assignments as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: volunteer_assignments.volunteer_assignments_staff_read
create policy volunteer_assignments_staff_read on public.volunteer_assignments as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- policy: weekly_entries.weekly_entries_organiser_all
create policy weekly_entries_organiser_all on public.weekly_entries as PERMISSIVE for ALL to authenticated using ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text]))) with check ((current_staff_role() = ANY (ARRAY['admin'::text, 'organiser'::text])));

-- policy: weekly_entries.weekly_entries_staff_read
create policy weekly_entries_staff_read on public.weekly_entries as PERMISSIVE for SELECT to authenticated using ((current_staff_role() IS NOT NULL));

-- trigger: bay_assignments_updated
CREATE TRIGGER bay_assignments_updated BEFORE UPDATE ON public.bay_assignments FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: event_sign_ins_updated
CREATE TRIGGER event_sign_ins_updated BEFORE UPDATE ON public.event_sign_ins FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: event_visitors_updated
CREATE TRIGGER event_visitors_updated BEFORE UPDATE ON public.event_visitors FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: events_updated
CREATE TRIGGER events_updated BEFORE UPDATE ON public.events FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: members_updated
CREATE TRIGGER members_updated BEFORE UPDATE ON public.members FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: membership_periods_updated
CREATE TRIGGER membership_periods_updated BEFORE UPDATE ON public.membership_periods FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: user_profiles_updated
CREATE TRIGGER user_profiles_updated BEFORE UPDATE ON public.user_profiles FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: visitors_set_updated_at
CREATE TRIGGER visitors_set_updated_at BEFORE UPDATE ON public.visitors FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: volunteer_assignments_updated
CREATE TRIGGER volunteer_assignments_updated BEFORE UPDATE ON public.volunteer_assignments FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- trigger: weekly_entries_updated
CREATE TRIGGER weekly_entries_updated BEFORE UPDATE ON public.weekly_entries FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- index: bay_assignments_pkey
CREATE UNIQUE INDEX bay_assignments_pkey ON public.bay_assignments USING btree (id);

-- index: bay_assignments_weekly_entry_id_detail_number_key
CREATE UNIQUE INDEX bay_assignments_weekly_entry_id_detail_number_key ON public.bay_assignments USING btree (weekly_entry_id, detail_number);

-- index: championship_loads_pkey
CREATE UNIQUE INDEX championship_loads_pkey ON public.championship_loads USING btree (id);

-- index: championship_scores_pkey
CREATE UNIQUE INDEX championship_scores_pkey ON public.championship_scores USING btree (id);

-- index: championship_scores_season_idx
CREATE INDEX championship_scores_season_idx ON public.championship_scores USING btree (season, distance, class_name);

-- index: championship_scores_season_wasra_number_class_name_distance_key
CREATE UNIQUE INDEX championship_scores_season_wasra_number_class_name_distance_key ON public.championship_scores USING btree (season, wasra_number, class_name, distance, night, detail);

-- index: class_mappings_pkey
CREATE UNIQUE INDEX class_mappings_pkey ON public.class_mappings USING btree (id);

-- index: class_mappings_source_shooting_class_distance_key
CREATE UNIQUE INDEX class_mappings_source_shooting_class_distance_key ON public.class_mappings USING btree (source_shooting_class, distance);

-- index: clubs_club_name_key
CREATE UNIQUE INDEX clubs_club_name_key ON public.clubs USING btree (club_name);

-- index: clubs_pkey
CREATE UNIQUE INDEX clubs_pkey ON public.clubs USING btree (id);

-- index: entry_submissions_event_idx
CREATE INDEX entry_submissions_event_idx ON public.entry_submissions USING btree (event_id);

-- index: entry_submissions_member_once
CREATE UNIQUE INDEX entry_submissions_member_once ON public.entry_submissions USING btree (event_id, wasra_number) WHERE (wasra_number IS NOT NULL);

-- index: entry_submissions_pkey
CREATE UNIQUE INDEX entry_submissions_pkey ON public.entry_submissions USING btree (id);

-- index: entry_submissions_time_idx
CREATE INDEX entry_submissions_time_idx ON public.entry_submissions USING btree (submitted_at);

-- index: entry_submissions_visitor_once
CREATE UNIQUE INDEX entry_submissions_visitor_once ON public.entry_submissions USING btree (event_id, lower(first_name), lower(surname)) WHERE (wasra_number IS NULL);

-- index: event_sign_ins_entry_unique
CREATE UNIQUE INDEX event_sign_ins_entry_unique ON public.event_sign_ins USING btree (event_id, weekly_entry_id) WHERE (weekly_entry_id IS NOT NULL);

-- index: event_sign_ins_pkey
CREATE UNIQUE INDEX event_sign_ins_pkey ON public.event_sign_ins USING btree (id);

-- index: event_visitors_event_visitor_unique
CREATE UNIQUE INDEX event_visitors_event_visitor_unique ON public.event_visitors USING btree (event_id, visitor_id) WHERE (visitor_id IS NOT NULL);

-- index: event_visitors_pkey
CREATE UNIQUE INDEX event_visitors_pkey ON public.event_visitors USING btree (id);

-- index: event_visitors_visitor_idx
CREATE INDEX event_visitors_visitor_idx ON public.event_visitors USING btree (visitor_id);

-- index: events_calendar_status_date_idx
CREATE INDEX events_calendar_status_date_idx ON public.events USING btree (calendar_status, event_date);

-- index: events_date_idx
CREATE INDEX events_date_idx ON public.events USING btree (event_date);

-- index: events_event_date_key
CREATE UNIQUE INDEX events_event_date_key ON public.events USING btree (event_date);

-- index: events_external_event_key_idx
CREATE UNIQUE INDEX events_external_event_key_idx ON public.events USING btree (external_event_key) WHERE (external_event_key IS NOT NULL);

-- index: events_one_active_event_idx
CREATE UNIQUE INDEX events_one_active_event_idx ON public.events USING btree (is_active_event) WHERE (is_active_event = true);

-- index: events_pkey
CREATE UNIQUE INDEX events_pkey ON public.events USING btree (id);

-- index: import_batches_pkey
CREATE UNIQUE INDEX import_batches_pkey ON public.import_batches USING btree (id);

-- index: import_column_mappings_pkey
CREATE UNIQUE INDEX import_column_mappings_pkey ON public.import_column_mappings USING btree (id);

-- index: import_column_mappings_source_column_key
CREATE UNIQUE INDEX import_column_mappings_source_column_key ON public.import_column_mappings USING btree (source_column);

-- index: import_issues_pkey
CREATE UNIQUE INDEX import_issues_pkey ON public.import_issues USING btree (id);

-- index: member_accounts_pkey
CREATE UNIQUE INDEX member_accounts_pkey ON public.member_accounts USING btree (user_id);

-- index: member_accounts_wasra_number_key
CREATE UNIQUE INDEX member_accounts_wasra_number_key ON public.member_accounts USING btree (wasra_number);

-- index: member_credentials_credential_value_key
CREATE UNIQUE INDEX member_credentials_credential_value_key ON public.member_credentials USING btree (credential_value);

-- index: member_credentials_pkey
CREATE UNIQUE INDEX member_credentials_pkey ON public.member_credentials USING btree (id);

-- index: member_invites_pkey
CREATE UNIQUE INDEX member_invites_pkey ON public.member_invites USING btree (id);

-- index: member_invites_wasra_number_key
CREATE UNIQUE INDEX member_invites_wasra_number_key ON public.member_invites USING btree (wasra_number);

-- index: member_portal_allowlist_pkey
CREATE UNIQUE INDEX member_portal_allowlist_pkey ON public.member_portal_allowlist USING btree (wasra_number);

-- index: members_name_idx
CREATE INDEX members_name_idx ON public.members USING btree (lower(surname), lower(first_name));

-- index: members_pkey
CREATE UNIQUE INDEX members_pkey ON public.members USING btree (id);

-- index: members_wasra_number_key
CREATE UNIQUE INDEX members_wasra_number_key ON public.members USING btree (wasra_number);

-- index: membership_periods_category_year_idx
CREATE INDEX membership_periods_category_year_idx ON public.membership_periods USING btree (membership_year, membership_category);

-- index: membership_periods_championship_year_idx
CREATE INDEX membership_periods_championship_year_idx ON public.membership_periods USING btree (membership_year, championship_eligible);

-- index: membership_periods_member_id_membership_year_key
CREATE UNIQUE INDEX membership_periods_member_id_membership_year_key ON public.membership_periods USING btree (member_id, membership_year);

-- index: membership_periods_pkey
CREATE UNIQUE INDEX membership_periods_pkey ON public.membership_periods USING btree (id);

-- index: open_competitors_pkey
CREATE UNIQUE INDEX open_competitors_pkey ON public.open_competitors USING btree (competitor_id);

-- index: score_seasons_pkey
CREATE UNIQUE INDEX score_seasons_pkey ON public.score_seasons USING btree (season);

-- index: scores_event_idx
CREATE INDEX scores_event_idx ON public.scores USING btree (event_id);

-- index: scores_pkey
CREATE UNIQUE INDEX scores_pkey ON public.scores USING btree (id);

-- index: scores_weekly_entry_id_detail_key
CREATE UNIQUE INDEX scores_weekly_entry_id_detail_key ON public.scores USING btree (weekly_entry_id, detail);

-- index: uq_open_competitor_wasra
CREATE UNIQUE INDEX uq_open_competitor_wasra ON public.open_competitors USING btree (wasra_number);

-- index: user_profiles_pkey
CREATE UNIQUE INDEX user_profiles_pkey ON public.user_profiles USING btree (user_id);

-- index: visitors_active_idx
CREATE INDEX visitors_active_idx ON public.visitors USING btree (is_active) WHERE (is_active = true);

-- index: visitors_name_idx
CREATE INDEX visitors_name_idx ON public.visitors USING btree (lower(surname), lower(first_name));

-- index: visitors_pkey
CREATE UNIQUE INDEX visitors_pkey ON public.visitors USING btree (id);

-- index: visitors_temporary_number_key
CREATE UNIQUE INDEX visitors_temporary_number_key ON public.visitors USING btree (temporary_number);

-- index: volunteer_assignments_event_id_detail_number_role_key
CREATE UNIQUE INDEX volunteer_assignments_event_id_detail_number_role_key ON public.volunteer_assignments USING btree (event_id, detail_number, role);

-- index: volunteer_assignments_pkey
CREATE UNIQUE INDEX volunteer_assignments_pkey ON public.volunteer_assignments USING btree (id);

-- index: weekly_entries_event_id_source_ticket_number_key
CREATE UNIQUE INDEX weekly_entries_event_id_source_ticket_number_key ON public.weekly_entries USING btree (event_id, source_ticket_number);

-- index: weekly_entries_event_idx
CREATE INDEX weekly_entries_event_idx ON public.weekly_entries USING btree (event_id);

-- index: weekly_entries_member_idx
CREATE INDEX weekly_entries_member_idx ON public.weekly_entries USING btree (member_id);

-- index: weekly_entries_pkey
CREATE UNIQUE INDEX weekly_entries_pkey ON public.weekly_entries USING btree (id);

-- index: weekly_entries_weid_idx
CREATE INDEX weekly_entries_weid_idx ON public.weekly_entries USING btree (weid);