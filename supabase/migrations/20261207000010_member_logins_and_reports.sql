-- WASRA platform – 010: member logins and reports
--
--   link_member_account   a signed-in person claims their register entry (WASRA number + surname).
--                         Member logins are OFF until Paul says: only WASRA numbers on
--                         platform.member_login_allowlist can link (the list starts empty).
--   member_portal_status  is this login linked, and to whom
--   get_sign_in_report    admins: who signed in to an event, with FAL
--   get_wapol_attendance_report  admins: members and visitors for the WA Police record
--
-- Run after 009. Safe to run more than once.

begin;

create table if not exists platform.member_login_allowlist (
    wasra_number integer primary key,
    note text,
    added_by uuid default auth.uid(),
    added_at timestamptz not null default now()
);

alter table platform.member_login_allowlist enable row level security;
drop policy if exists member_login_allowlist_admin on platform.member_login_allowlist;
create policy member_login_allowlist_admin on platform.member_login_allowlist for all to authenticated
    using (platform.is_association_admin()) with check (platform.is_association_admin());
grant select, insert, update, delete on platform.member_login_allowlist to authenticated;
grant all on platform.member_login_allowlist to service_role;
revoke all on platform.member_login_allowlist from anon;

create or replace function platform.link_member_account(p_wasra text, p_surname text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_wasra integer;
    v_surname text := regexp_replace(btrim(coalesce(p_surname, '')), '\s+', ' ', 'g');
    v_person platform.people%rowtype;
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
    if exists (select 1 from platform.member_accounts where user_id = auth.uid()) then
        return jsonb_build_object('outcome', 'already_linked', 'message', 'Your login is already linked to a member.');
    end if;
    if coalesce(p_wasra, '') !~ '^\s*[0-9]{1,6}\s*$' or v_surname = '' then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Enter your WASRA number (digits only) and surname.');
    end if;
    v_wasra := btrim(p_wasra)::integer;

    select * into v_person from platform.people p
    where p.wasra_number = v_wasra and p.is_active
      and regexp_replace(lower(p.surname), '[^a-z]', '', 'g') = regexp_replace(lower(v_surname), '[^a-z]', '', 'g');
    if v_person.id is null then
        return jsonb_build_object('outcome', 'member_not_found',
            'message', 'We could not match that WASRA number and surname to a member. Check your membership card.');
    end if;

    if not exists (select 1 from platform.member_login_allowlist where wasra_number = v_wasra) then
        return jsonb_build_object('outcome', 'not_in_beta',
            'message', 'Member logins are not open yet. You can still enter using the normal entry page.');
    end if;

    begin
        insert into platform.member_accounts (user_id, person_id) values (auth.uid(), v_person.id);
    exception when unique_violation then
        return jsonb_build_object('outcome', 'already_claimed',
            'message', 'That membership already has a login. Ask an organiser if this is a mistake.');
    end;

    return jsonb_build_object('outcome', 'linked', 'wasra_number', v_wasra,
        'first_name', v_person.first_name, 'surname', v_person.surname);
end;
$$;

create or replace function platform.member_portal_status()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when auth.uid() is null then jsonb_build_object('outcome', 'not_signed_in')
        when platform.my_person_id() is null then jsonb_build_object('outcome', 'not_linked')
        else (select jsonb_build_object('outcome', 'linked', 'wasra_number', p.wasra_number,
                     'first_name', coalesce(p.preferred_name, p.first_name, ''), 'surname', p.surname,
                     'current_member', platform.is_current_member(p.id))
              from platform.people p where p.id = platform.my_person_id())
    end
$$;

-- Who signed in to an event (admins of the event's organiser).
create or replace function platform.get_sign_in_report(p_event_id bigint)
returns table (first_name text, surname text, wasra_number integer, fal text)
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not platform.can_for_event(p_event_id, array['admin']) then
        raise exception 'Only an administrator may download the sign-in report' using errcode = '42501';
    end if;
    return query
    select p.first_name, p.surname, p.wasra_number,
           coalesce(nullif(btrim(pp.firearms_authority), ''), nullif(btrim(en.firearms_authority_snapshot), ''), 'Collect FAL')
    from platform.sign_ins si
    join platform.people p on p.id = si.person_id
    left join platform.people_private pp on pp.person_id = p.id
    left join platform.entries en on en.id = si.entry_id
    where si.event_id = p_event_id and si.status in ('signed_in', 'late_entry', 'attendance_only')
    order by p.surname, p.first_name;
end;
$$;

-- Members and visitors for the WA Police attendance record (admins of the event's organiser).
create or replace function platform.get_wapol_attendance_report(p_event_id bigint)
returns table (report_type text, attendance_date date, first_name text, surname text,
               date_of_birth date, firearm_authority_number text, declaration_received text)
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not platform.can_for_event(p_event_id, array['admin']) then
        raise exception 'Only an administrator may download the WA Police report' using errcode = '42501';
    end if;
    return query
    select 'Member'::text, e.event_date, p.first_name, p.surname, null::date,
           coalesce(nullif(btrim(pp.firearms_authority), ''), nullif(btrim(en.firearms_authority_snapshot), ''), 'Collect FAL'),
           ''::text
    from platform.sign_ins si
    join platform.events e on e.id = si.event_id
    join platform.people p on p.id = si.person_id
    left join platform.people_private pp on pp.person_id = p.id
    left join platform.entries en on en.id = si.entry_id
    where si.event_id = p_event_id and si.status in ('signed_in', 'late_entry', 'attendance_only')
    union all
    select 'Visitor'::text, e.event_date, v.first_name, v.surname,
           case when nullif(btrim(ev.firearms_authority), '') is null then ev.date_of_birth end,
           coalesce(nullif(btrim(ev.firearms_authority), ''), ''),
           case when ev.wapol_declaration_completed then 'Yes' else 'No' end
    from platform.event_visitors ev
    join platform.events e on e.id = ev.event_id
    join platform.visitors v on v.id = ev.visitor_id
    where ev.event_id = p_event_id
    order by 1, 4, 3;
end;
$$;

do $do$
declare
    f text;
begin
    foreach f in array array[
        'platform.link_member_account(text, text)', 'platform.member_portal_status()',
        'platform.get_sign_in_report(bigint)', 'platform.get_wapol_attendance_report(bigint)']
    loop
        execute format('revoke all on function %s from public, anon', f);
        execute format('grant execute on function %s to authenticated, service_role', f);
    end loop;
end
$do$;

commit;
