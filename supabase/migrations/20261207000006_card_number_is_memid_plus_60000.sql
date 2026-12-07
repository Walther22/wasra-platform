-- WASRA platform – 006: the WASRA number on the card is memberT.MEMID + 60000
--
-- Found while copying WASPS: card 62348 is MEMID 2348 (171 of 172 WASPS members match by name).
-- So people.wasra_number now holds the card number, and people.memid holds MEMID for
-- matching against WASRA One (memberT, PaidT).
--
--   1. remove people the first WASPS copy added by mistake (no MEMID link, created by that copy)
--   2. add people.memid; move existing register numbers to card numbers
--   3. the WASRA One copy matches on MEMID and writes card numbers
--
-- Run after 005. Safe to run more than once.

begin;

alter table platform.people add column if not exists memid bigint unique;

-- 1. People created by the WASPS copy before this fix (they duplicate register entries).
delete from platform.people p
where p.source = 'wasps' and p.memid is null and p.wasra_number >= 60000
  and exists (select 1 from platform.people x where x.source = 'membert' and x.memid is null and x.wasra_number = p.wasra_number - 60000);

-- 2. Register entries from memberT: MEMID kept, card number = MEMID + 60000.
update platform.people
set memid = wasra_number, wasra_number = wasra_number + 60000
where source = 'membert' and memid is null and wasra_number < 60000;

update platform.credentials c
set credential_value = p.wasra_number::text
from platform.people p
where p.id = c.person_id and c.credential_type = 'wasra_card'
  and c.credential_value = p.memid::text;

update platform.copy_issues set resolved_at = now()
where resolved_at is null and issue_code in ('wasps_not_in_register', 'not_in_membert');

-- 3. The card number for a MEMID.
create or replace function platform.card_number(p_memid bigint)
returns integer
language sql
immutable
set search_path = ''
as $$
    select (p_memid + 60000)::integer
$$;

-- The WASRA One copy, matching on MEMID.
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
    if not (platform.is_association_admin() or (auth.uid() is null and current_user in ('postgres', 'service_role'))) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only a WASRA administrator may run the copy.');
    end if;
    if not pg_try_advisory_xact_lock(hashtext('platform.copy_from_wasra_one')) then
        return jsonb_build_object('outcome', 'busy', 'message', 'A copy is already running. Try again shortly.');
    end if;

    insert into platform.copy_runs (source) values ('wasra_one') returning id into v_run;

    -- 1. Clubs
    update platform.organisers o
    set clubt_id = c."CLUBID"
    from public."ClubT" c
    where o.clubt_id is null and o.kind = 'club'
      and not exists (select 1 from platform.organisers x where x.clubt_id = c."CLUBID")
      and (   (o.code = 'WASPS' and c."Club_Name" ilike '%precision%')
           or (o.code = 'KALA'  and c."Club_Name" ilike '%kalamunda%')
           or (o.code = 'SUBI'  and c."Club_Name" ilike '%subiaco%')
           or (o.code = 'DONNY' and c."Club_Name" ilike '%donnybrook%'));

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

    -- 2. People (named MEMIDs only)
    drop table if exists pg_temp._m;
    create temp table _m on commit drop as
    select distinct on (m."MEMID")
           m."MEMID" as memid,
           platform.card_number(m."MEMID") as wasra_number,
           nullif(btrim(m."Given Name"), '') as first_name,
           nullif(btrim(m."Mid_Nam"), '') as middle_name,
           btrim(m."Surname") as surname,
           m."Sex"::text as sex,
           m."Club No" as club_no,
           m."DOB" as dob_text,
           platform.parse_loose_date(m."DOB") as dob
    from public."memberT" m
    where m."MEMID" is not null and m."MEMID" > 0 and m."MEMID" < 2000000000
      and nullif(btrim(m."Surname"), '') is not null
    order by m."MEMID";

    select count(*) into n from public."memberT" m where nullif(btrim(m."Surname"), '') is null;
    v_summary := v_summary || jsonb_build_object('numbers_without_name_skipped', n);

    -- A person first added from WASPS gets linked to their MEMID (names from memberT).
    update platform.people p
    set memid = m.memid, first_name = m.first_name, middle_name = m.middle_name, surname = m.surname, sex = m.sex
    from pg_temp._m m
    where p.memid is null and p.wasra_number = m.wasra_number;

    insert into platform.people (memid, wasra_number, first_name, middle_name, surname, sex, source)
    select memid, wasra_number, first_name, middle_name, surname, sex, 'membert'
    from pg_temp._m
    on conflict (memid) do update
    set wasra_number = excluded.wasra_number,
        first_name = excluded.first_name,
        middle_name = excluded.middle_name,
        surname = excluded.surname,
        sex = excluded.sex
    where (platform.people.wasra_number, platform.people.first_name, platform.people.middle_name,
           platform.people.surname, platform.people.sex)
          is distinct from (excluded.wasra_number, excluded.first_name, excluded.middle_name,
                            excluded.surname, excluded.sex);
    get diagnostics n = row_count;
    v_summary := v_summary || jsonb_build_object('people_added_or_changed', n,
                                                 'people_in_memberT', (select count(*) from pg_temp._m));

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'memberT', p.wasra_number::text, 'not_in_membert',
           'WASRA number ' || p.wasra_number || ' (' || p.surname || ') is in the platform but has no name in memberT.'
    from platform.people p
    where not exists (select 1 from pg_temp._m m where m.memid = p.memid);

    insert into platform.people_private (person_id, date_of_birth)
    select p.id, m.dob
    from pg_temp._m m join platform.people p on p.memid = m.memid
    where m.dob is not null
    on conflict (person_id) do update
    set date_of_birth = excluded.date_of_birth
    where platform.people_private.date_of_birth is distinct from excluded.date_of_birth;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'memberT', m.wasra_number::text, 'dob_unreadable',
           'Date of birth for WASRA number ' || m.wasra_number || ' could not be read.'
    from pg_temp._m m
    where m.dob is null and nullif(btrim(m.dob_text), '') is not null;

    update platform.club_memberships cm
    set is_home = false
    from pg_temp._m m
    join platform.people p on p.memid = m.memid
    join platform.organisers o on o.clubt_id = m.club_no
    where cm.person_id = p.id and cm.is_home and cm.organiser_id <> o.id;

    insert into platform.club_memberships (person_id, organiser_id, is_home)
    select p.id, o.id, true
    from pg_temp._m m
    join platform.people p on p.memid = m.memid
    join platform.organisers o on o.clubt_id = m.club_no
    on conflict (person_id, organiser_id) do update
    set is_home = true
    where not platform.club_memberships.is_home;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'memberT', m.wasra_number::text, 'club_unknown',
           'WASRA number ' || m.wasra_number || ' has club number ' || coalesce(m.club_no::text, '(blank)') || ', which is not in ClubT.'
    from pg_temp._m m
    where not exists (select 1 from platform.organisers o where o.clubt_id = m.club_no);

    -- 3. Financial years and paid membership
    insert into platform.financial_years (id, label)
    select distinct pt."FKFYID", 'Year ' || pt."FKFYID"
    from public."PaidT" pt
    where pt."FKFYID" is not null
    on conflict (id) do nothing;

    if p_current_financial_year is not null
       or not exists (select 1 from platform.financial_years where is_current) then
        update platform.financial_years set is_current = false where is_current;
        update platform.financial_years set is_current = true where id = coalesce(p_current_financial_year, 3);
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
    select v_run, 'PaidT', pt."ID"::text, 'paid_incomplete',
           'PaidT row ' || pt."ID" || ' has no ' ||
           case when pt."FKMemID" is null and pt."FKFYID" is null then 'WASRA number or year'
                when pt."FKMemID" is null then 'WASRA number' else 'year' end || ', so it was not copied.'
    from public."PaidT" pt
    where pt."FKMemID" is null or pt."FKFYID" is null;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'PaidT', pt."FKMemID"::text || '/' || pt."FKFYID"::text, 'paid_duplicate',
           'WASRA number ' || platform.card_number(pt."FKMemID") || ' has ' || count(*) || ' PaidT rows for year ' || pt."FKFYID" || '. The latest (highest ID) was used.'
    from public."PaidT" pt
    where pt."FKMemID" is not null and pt."FKFYID" is not null
    group by pt."FKMemID", pt."FKFYID"
    having count(*) > 1;

    insert into platform.copy_issues (run_id, source_table, source_key, issue_code, message)
    select v_run, 'PaidT', p.paid_id::text, 'paid_member_unknown',
           'PaidT row ' || p.paid_id || ' is for WASRA number ' || platform.card_number(p.memid) || ', which has no name in memberT.'
    from pg_temp._p p
    where not exists (select 1 from platform.people x where x.memid = p.memid);

    insert into platform.association_memberships (
        person_id, financial_year_id, member_type, member_type_code, paid, paid_on, nif_signed,
        tra_terms_accepted, wasra_terms_accepted, card_printed, committee_approval, notes, source_paid_id)
    select x.id, p.fy, p.member_type, p.member_type_code, true, p.paid_on, p.nif_signed,
           p.tra_tc, p.wasra_tc, p.card_printed, p.committee_approval, p.note, p.paid_id
    from pg_temp._p p
    join platform.people x on x.memid = p.memid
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

    -- Card values: the WASRA number printed on the card.
    insert into platform.credentials (person_id, credential_type, credential_value)
    select p.id, 'wasra_card', p.wasra_number::text
    from platform.people p
    on conflict (credential_value) do nothing;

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

revoke all on function platform.card_number(bigint) from public, anon;
grant execute on function platform.card_number(bigint) to authenticated, service_role;

commit;
