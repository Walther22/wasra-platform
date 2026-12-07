-- WASRA platform – 002: copy from WASRA One
--
-- platform.copy_from_wasra_one() copies the old WASRA tables into the platform:
--   ClubT   -> organisers (one per club; the four platform clubs are linked by name)
--   memberT -> people (only numbers that have a surname), date of birth, home club
--   PaidT   -> financial years and paid WASRA membership per year
--
-- It only READS public."ClubT", public."memberT" and public."PaidT"; it never changes them.
-- Re-run it as often as needed during the parallel run: each run updates the same rows.
-- Anything it cannot decide is listed in platform.copy_issues for an admin.
--
-- Run after 001. Safe to run more than once.

begin;

-- ---------------------------------------------------------------------------
-- Copy log
-- ---------------------------------------------------------------------------
create table if not exists platform.copy_runs (
    id bigint generated always as identity primary key,
    source text not null check (source in ('wasra_one', 'wasps')),
    started_at timestamptz not null default now(),
    finished_at timestamptz,
    run_by uuid default auth.uid(),
    summary jsonb
);

create table if not exists platform.copy_issues (
    id bigint generated always as identity primary key,
    run_id bigint not null references platform.copy_runs (id) on delete cascade,
    source_table text not null,
    source_key text,
    issue_code text not null,
    message text not null,
    resolved_at timestamptz,
    resolved_by uuid
);

create index if not exists copy_issues_run_idx on platform.copy_issues (run_id, issue_code);

alter table platform.copy_runs enable row level security;
alter table platform.copy_issues enable row level security;

drop policy if exists copy_runs_admin on platform.copy_runs;
create policy copy_runs_admin on platform.copy_runs for select to authenticated
    using (platform.is_association_admin());

drop policy if exists copy_issues_admin on platform.copy_issues;
create policy copy_issues_admin on platform.copy_issues for all to authenticated
    using (platform.is_association_admin()) with check (platform.is_association_admin());

grant select on platform.copy_runs to authenticated;
grant select, update on platform.copy_issues to authenticated;
grant all on platform.copy_runs, platform.copy_issues to service_role;

-- ---------------------------------------------------------------------------
-- Tolerant readers for the text columns that came from Access
-- ---------------------------------------------------------------------------
-- Dates: 2026-03-01, 2026-03-01 00:00:00, 1/3/2026, 01/03/2026 10:00:00, 1/3/26 (day first).
create or replace function platform.parse_loose_date(p text)
returns date
language plpgsql
immutable
set search_path = ''
as $$
declare
    v text := btrim(coalesce(p, ''));
    d date;
    yy integer;
begin
    if v = '' then
        return null;
    end if;
    v := split_part(split_part(v, ' ', 1), 'T', 1);
    begin
        if v ~ '^\d{4}-\d{1,2}-\d{1,2}$' then
            d := to_date(v, 'YYYY-MM-DD');
        elsif v ~ '^\d{1,2}/\d{1,2}/\d{4}$' then
            d := to_date(v, 'DD/MM/YYYY');
        elsif v ~ '^\d{1,2}/\d{1,2}/\d{2}$' then
            yy := split_part(v, '/', 3)::integer;
            d := to_date(split_part(v, '/', 1) || '/' || split_part(v, '/', 2) || '/' ||
                         case when yy > (extract(year from current_date)::integer % 100) then 1900 + yy else 2000 + yy end,
                         'DD/MM/YYYY');
        else
            return null;
        end if;
    exception when others then
        return null;
    end;
    -- to_date accepts 31/02; make sure the text really was that date.
    if v ~ '/' and extract(day from d)::integer <> split_part(v, '/', 1)::integer then
        return null;
    end if;
    if d < date '1900-01-01' or d > current_date + 366 then
        return null;
    end if;
    return d;
end;
$$;

-- Yes/no: Y, Yes, True, T, -1, 1  /  N, No, False, F, 0. Anything else is unknown (null).
create or replace function platform.parse_yes_no(p text)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select case
        when lower(btrim(coalesce(p, ''))) in ('y', 'yes', 'true', 't', '-1', '1') then true
        when lower(btrim(coalesce(p, ''))) in ('n', 'no', 'false', 'f', '0') then false
        else null
    end
$$;

-- ---------------------------------------------------------------------------
-- The copy
-- ---------------------------------------------------------------------------
create or replace function platform.copy_from_wasra_one(p_current_financial_year bigint default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_run bigint;
    n integer;
    v_summary jsonb := '{}'::jsonb;
begin
    -- WASRA admins from the app, or the database owner / service key from a script.
    if not (platform.is_association_admin() or (auth.uid() is null and current_user in ('postgres', 'service_role'))) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only a WASRA administrator may run the copy.');
    end if;

    -- One copy at a time.
    if not pg_try_advisory_xact_lock(hashtext('platform.copy_from_wasra_one')) then
        return jsonb_build_object('outcome', 'busy', 'message', 'A copy is already running. Try again shortly.');
    end if;

    insert into platform.copy_runs (source) values ('wasra_one') returning id into v_run;

    -- -------------------------------------------------------------------
    -- 1. Clubs. Link the platform clubs by name the first time; every other
    --    club becomes an inactive organiser so members' home clubs are kept.
    -- -------------------------------------------------------------------
    update platform.organisers o
    set clubt_id = c."CLUBID"
    from public."ClubT" c
    where o.clubt_id is null and o.kind = 'club'
      and not exists (select 1 from platform.organisers x where x.clubt_id = c."CLUBID")
      and (
           (o.code = 'WASPS' and c."Club_Name" ilike '%precision%')
        or (o.code = 'KALA'  and c."Club_Name" ilike '%kalamunda%')
        or (o.code = 'SUBI'  and c."Club_Name" ilike '%subiaco%')
        or (o.code = 'DONNY' and c."Club_Name" ilike '%donnybrook%')
      );

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'ClubT', o.code, 'club_not_linked',
           o.name || ' could not be matched to a club in ClubT. Set organisers.clubt_id by hand.'
    from platform.organisers o
    where o.kind = 'club' and o.code in ('WASPS', 'KALA', 'SUBI', 'DONNY') and o.clubt_id is null;

    insert into platform.organisers (code, name, kind, clubt_id, is_active)
    select 'C' || c."CLUBID", coalesce(nullif(btrim(c."Club_Name"), ''), 'Club ' || c."CLUBID"), 'club', c."CLUBID", false
    from public."ClubT" c
    where not exists (select 1 from platform.organisers o where o.clubt_id = c."CLUBID")
      and not exists (select 1 from platform.organisers o where o.code = 'C' || c."CLUBID");
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('clubs_added', n);

    -- -------------------------------------------------------------------
    -- 2. People: only memberT numbers that have a surname.
    -- -------------------------------------------------------------------
    drop table if exists pg_temp._m;
    create temp table _m on commit drop as
    select distinct on (m."MEMID") m."MEMID"::integer as wasra_number,
           nullif(btrim(m."Given Name"), '') as first_name,
           nullif(btrim(m."Mid_Nam"), '') as middle_name,
           btrim(m."Surname") as surname,
           m."Sex"::text as sex,
           m."Club No" as club_no,
           m."DOB" as dob_text,
           platform.parse_loose_date(m."DOB") as dob
    from public."memberT" m
    where m."MEMID" is not null and m."MEMID" > 0 and m."MEMID" < 2147483647
      and nullif(btrim(m."Surname"), '') is not null
    order by m."MEMID";

    select count(*) into n from public."memberT" m where nullif(btrim(m."Surname"), '') is null;
    v_summary := v_summary || jsonb_build_object('numbers_without_name_skipped', n);

    insert into platform.people (wasra_number, first_name, middle_name, surname, sex, source)
    select wasra_number, first_name, middle_name, surname, sex, 'membert'
    from pg_temp._m
    on conflict (wasra_number) do update
    set first_name = excluded.first_name,
        middle_name = excluded.middle_name,
        surname = excluded.surname,
        sex = excluded.sex
    where (platform.people.first_name, platform.people.middle_name, platform.people.surname, platform.people.sex)
          is distinct from (excluded.first_name, excluded.middle_name, excluded.surname, excluded.sex);
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('people_added_or_changed', n,
                                                 'people_in_memberT', (select count(*) from pg_temp._m));

    -- In the platform but no longer named in memberT: never deleted, flagged.
    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'memberT', p.wasra_number::text, 'not_in_membert',
           'WASRA number ' || p.wasra_number || ' (' || p.surname || ') is in the platform but has no name in memberT.'
    from platform.people p
    where p.source = 'membert'
      and not exists (select 1 from pg_temp._m m where m.wasra_number = p.wasra_number);

    -- Date of birth (admin only). Only set when it can be read; never blanked.
    insert into platform.people_private (person_id, date_of_birth)
    select p.id, m.dob
    from pg_temp._m m join platform.people p on p.wasra_number = m.wasra_number
    where m.dob is not null
    on conflict (person_id) do update
    set date_of_birth = excluded.date_of_birth
    where platform.people_private.date_of_birth is distinct from excluded.date_of_birth;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'memberT', m.wasra_number::text, 'dob_unreadable',
           'Date of birth for WASRA number ' || m.wasra_number || ' could not be read.'
    from pg_temp._m m
    where m.dob is null and nullif(btrim(m.dob_text), '') is not null;

    -- Home club from memberT."Club No". memberT decides the home club.
    update platform.club_memberships cm
    set is_home = false
    from pg_temp._m m
    join platform.people p on p.wasra_number = m.wasra_number
    join platform.organisers o on o.clubt_id = m.club_no
    where cm.person_id = p.id and cm.is_home and cm.organiser_id <> o.id;

    insert into platform.club_memberships (person_id, organiser_id, is_home)
    select p.id, o.id, true
    from pg_temp._m m
    join platform.people p on p.wasra_number = m.wasra_number
    join platform.organisers o on o.clubt_id = m.club_no
    on conflict (person_id, organiser_id) do update
    set is_home = true
    where not platform.club_memberships.is_home;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'memberT', m.wasra_number::text, 'club_unknown',
           'WASRA number ' || m.wasra_number || ' has club number ' || coalesce(m.club_no::text, '(blank)') || ', which is not in ClubT.'
    from pg_temp._m m
    where not exists (select 1 from platform.organisers o where o.clubt_id = m.club_no);

    -- -------------------------------------------------------------------
    -- 3. Financial years and paid membership (PaidT).
    -- -------------------------------------------------------------------
    insert into platform.financial_years (id, label)
    select distinct pt."FKFYID", 'Year ' || pt."FKFYID"
    from public."PaidT" pt
    where pt."FKFYID" is not null
    on conflict (id) do nothing;

    -- Current year: the one asked for, else keep the current one, else 3 (as WASRA One does today).
    if p_current_financial_year is not null
       or not exists (select 1 from platform.financial_years where is_current) then
        update platform.financial_years set is_current = false where is_current;
        update platform.financial_years set is_current = true
        where id = coalesce(p_current_financial_year, 3);
    end if;

    drop table if exists pg_temp._p;
    create temp table _p on commit drop as
    select distinct on (pt."FKMemID", pt."FKFYID")
           pt."ID" as paid_id, pt."FKMemID" as memid, pt."FKFYID" as fy,
           nullif(btrim(pt."Mtype"), '') as member_type,
           nullif(btrim(pt."FKMemTypID"), '') as member_type_code,
           platform.parse_loose_date(pt."EntryDate") as paid_on,
           platform.parse_yes_no(pt."NIFSigned") as nif_signed,
           platform.parse_yes_no(pt."TRA_TC") as tra_tc,
           platform.parse_yes_no(pt."WASRA_TC") as wasra_tc,
           platform.parse_yes_no(pt."CardPrinted") as card_printed,
           nullif(btrim(pt."CommiteeApproval"), '') as committee_approval,
           nullif(btrim(pt."ANote"), '') as note
    from public."PaidT" pt
    where pt."FKMemID" is not null and pt."FKFYID" is not null
    order by pt."FKMemID", pt."FKFYID", pt."ID" desc;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'PaidT', pt."FKMemID"::text || '/' || pt."FKFYID"::text, 'paid_duplicate',
           'WASRA number ' || pt."FKMemID" || ' has ' || count(*) || ' PaidT rows for year ' || pt."FKFYID" || '. The latest (highest ID) was used.'
    from public."PaidT" pt
    where pt."FKMemID" is not null and pt."FKFYID" is not null
    group by pt."FKMemID", pt."FKFYID"
    having count(*) > 1;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'PaidT', pt."ID"::text, 'paid_incomplete',
           'PaidT row ' || pt."ID" || ' has no ' ||
           case when pt."FKMemID" is null and pt."FKFYID" is null then 'WASRA number or year'
                when pt."FKMemID" is null then 'WASRA number' else 'year' end || ', so it was not copied.'
    from public."PaidT" pt
    where pt."FKMemID" is null or pt."FKFYID" is null;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'PaidT', p.paid_id::text, 'paid_member_unknown',
           'PaidT row ' || p.paid_id || ' is for WASRA number ' || p.memid || ', which has no name in memberT.'
    from pg_temp._p p
    where not exists (select 1 from platform.people x where x.wasra_number = p.memid);

    insert into platform.association_memberships (
        person_id, financial_year_id, member_type, member_type_code, paid, paid_on, nif_signed,
        tra_terms_accepted, wasra_terms_accepted, card_printed, committee_approval, notes, source_paid_id)
    select x.id, p.fy, p.member_type, p.member_type_code, true, p.paid_on, p.nif_signed,
           p.tra_tc, p.wasra_tc, p.card_printed, p.committee_approval, p.note, p.paid_id
    from pg_temp._p p
    join platform.people x on x.wasra_number = p.memid
    on conflict (person_id, financial_year_id) do update
    set member_type = excluded.member_type,
        member_type_code = excluded.member_type_code,
        paid_on = excluded.paid_on,
        nif_signed = excluded.nif_signed,
        tra_terms_accepted = excluded.tra_terms_accepted,
        wasra_terms_accepted = excluded.wasra_terms_accepted,
        card_printed = excluded.card_printed,
        committee_approval = excluded.committee_approval,
        notes = excluded.notes,
        source_paid_id = excluded.source_paid_id
    where (platform.association_memberships.member_type, platform.association_memberships.member_type_code,
           platform.association_memberships.paid_on, platform.association_memberships.nif_signed,
           platform.association_memberships.tra_terms_accepted, platform.association_memberships.wasra_terms_accepted,
           platform.association_memberships.card_printed, platform.association_memberships.committee_approval,
           platform.association_memberships.notes, platform.association_memberships.source_paid_id)
          is distinct from
          (excluded.member_type, excluded.member_type_code, excluded.paid_on, excluded.nif_signed,
           excluded.tra_terms_accepted, excluded.wasra_terms_accepted, excluded.card_printed,
           excluded.committee_approval, excluded.notes, excluded.source_paid_id);
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('paid_memberships_added_or_changed', n);

    -- -------------------------------------------------------------------
    -- Card values: the WASRA number is printed on the card.
    -- -------------------------------------------------------------------
    insert into platform.credentials (person_id, credential_type, credential_value)
    select p.id, 'wasra_card', p.wasra_number::text
    from platform.people p
    on conflict (credential_value) do nothing;

    -- -------------------------------------------------------------------
    -- Totals, for checking against WASRA One.
    -- -------------------------------------------------------------------
    v_summary := v_summary || jsonb_build_object(
        'people_total', (select count(*) from platform.people),
        'current_year', (select id from platform.financial_years where is_current),
        'current_members', (select count(*) from platform.association_memberships am
                            join platform.financial_years fy on fy.id = am.financial_year_id and fy.is_current),
        'issues', coalesce((select jsonb_object_agg(issue_code, c) from (
                      select issue_code, count(*) c from platform.copy_issues where run_id = v_run group by issue_code) i),
                  '{}'::jsonb));

    update platform.copy_runs set finished_at = now(), summary = v_summary where id = v_run;

    return jsonb_build_object('outcome', 'copied', 'run_id', v_run) || v_summary;
end;
$$;

-- Current WASRA member? (paid for the current financial year)
create or replace function platform.is_current_member(p_person_id bigint)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from platform.association_memberships am
        join platform.financial_years fy on fy.id = am.financial_year_id and fy.is_current
        where am.person_id = p_person_id and am.paid
    )
$$;

revoke all on function platform.copy_from_wasra_one(bigint) from public, anon;
revoke all on function platform.parse_loose_date(text), platform.parse_yes_no(text) from public, anon;
revoke all on function platform.is_current_member(bigint) from public, anon;
grant execute on function platform.copy_from_wasra_one(bigint) to authenticated, service_role;
grant execute on function platform.is_current_member(bigint) to authenticated, service_role;

commit;
