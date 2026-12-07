\set ON_ERROR_STOP 0
insert into auth.users values ('00000000-0000-0000-0000-000000000002','captain@wasps.club',now(),null),('00000000-0000-0000-0000-000000000004','kala@x.com',now(),null);
insert into platform.staff_roles (organiser_id,email,role) select id,'kala@x.com','admin' from platform.organisers where code='KALA';
create or replace function pg_temp.as_user(uid text) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub',uid)::text, false) $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002');
\echo '--- captain creates two WASPS events same day (different names) and one KALA event (blocked)'
insert into platform.events (organiser_id, venue_id, event_date, name) select o.id, v.id, '2027-02-04', 'Thursday' from platform.organisers o, platform.venues v where o.code='WASPS' and v.code='WHITEMAN';
insert into platform.events (organiser_id, venue_id, event_date, name) select o.id, v.id, '2027-02-04', 'Special' from platform.organisers o, platform.venues v where o.code='WASPS' and v.code='WHITEMAN';
insert into platform.events (organiser_id, event_date, name) select id, '2027-02-04', 'Kala night' from platform.organisers where code='KALA';
\echo '--- entry, bays (detail 5 must fail), score with wrong event must fail'
insert into platform.entries (event_id, organiser_id, person_id, entry_name, target_type, distance) select e.id, 0, p.id, 'Alice Ames', 'E', '50m' from platform.events e, platform.people p where e.name='Thursday' and p.wasra_number=100;
select organiser_id = (select id from platform.organisers where code='WASPS') as organiser_fixed from platform.entries;
insert into platform.bay_assignments (entry_id, detail_number, bay_number) select id, 1, 5 from platform.entries;
insert into platform.bay_assignments (entry_id, detail_number, bay_number) select id, 5, 5 from platform.entries;
insert into platform.scores (event_id, entry_id, detail, score, source) select e.id, en.id, 1, 98.5, 'manual' from platform.entries en, platform.events e where e.name='Special';
insert into platform.scores (event_id, entry_id, detail, score, source) select en.event_id, en.id, 1, 98.5, 'manual' from platform.entries en;
insert into platform.visitors (first_name, surname) values ('Vic','Visitor') returning temporary_number;
\echo '--- KALA admin sees: events, entries, scores, bays, visitors (expect 0 0 0 0 0)'
select pg_temp.as_user('00000000-0000-0000-0000-000000000004');
select (select count(*) from platform.events),(select count(*) from platform.entries),(select count(*) from platform.scores),(select count(*) from platform.bay_assignments),(select count(*) from platform.visitors);
\echo '--- captain sees (expect 2 1 1 1 1)'
select pg_temp.as_user('00000000-0000-0000-0000-000000000002');
select (select count(*) from platform.events),(select count(*) from platform.entries),(select count(*) from platform.scores),(select count(*) from platform.bay_assignments),(select count(*) from platform.visitors);
