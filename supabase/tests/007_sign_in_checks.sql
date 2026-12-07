\set ON_ERROR_STOP 0
insert into auth.users values ('00000000-0000-0000-0000-000000000002','captain@wasps.club',now(),null),('00000000-0000-0000-0000-000000000004','kala@x.com',now(),null);
insert into platform.staff_roles (organiser_id,email,role) select id,'kala@x.com','admin' from platform.organisers where code='KALA';
create or replace function pg_temp.as_user(uid text) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub',uid)::text, false) $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002') \g /dev/null
\echo 1 create event + open
select platform.create_calendar_event((select id from platform.organisers where code='WASPS'), '2027-02-04', 'Thursday night')->>'outcome';
select platform.set_event_sign_in_state((select id from platform.events limit 1), true)->>'outcome';
insert into platform.entries (event_id, organiser_id, person_id, entry_name, target_type, distance, shooting_class_snapshot) select e.id, 0, p.id, 'Paul Donohoe','E','50m','Benchrest' from platform.events e, platform.people p where p.wasra_number=62348;
insert into platform.bay_assignments (entry_id, detail_number, bay_number) select id, 1, 22 from platform.entries;
\echo 2 scan card (no event id, picks active), scan again, unknown card
select platform.scan_member('62348')->>'outcome', platform.scan_member('62348')->>'outcome', platform.scan_member('99999')->>'outcome';
select platform.scan_member('62348')->>'d1' as bay_d1, platform.scan_member('62348')->>'warning_code' as warning;
\echo 3 not entered member, batch
select platform.scan_member('62333')->>'outcome';
select platform.scan_member_batch(array['62348','62333','x'])->'summary';
\echo 4 undo, late entry for 62333 with bays, roster
select platform.undo_sign_in((select id from platform.sign_ins limit 1))->>'outcome';
select platform.add_late_entry_and_sign_in((select id from platform.events limit 1), (select id from platform.people where wasra_number=62333), 'E','50m','Benchrest', null, '{"1":5,"2":6}', true, true)->>'outcome';
select platform.add_late_entry_and_sign_in((select id from platform.events limit 1), (select id from platform.people where wasra_number=62309), 'E','50m','Benchrest', null, '{"7":5}')->>'outcome';
select jsonb_array_length(platform.event_roster((select id from platform.events limit 1))->'rows') roster_rows;
select platform.search_members('donoh')->'members'->0->>'wasra_number';
\echo 5 visitors
select platform.create_and_sign_in_visitor((select id from platform.events limit 1),'New','Person','declaration',null,'1990-01-01',true)->>'temporary_number';
select platform.create_and_sign_in_visitor((select id from platform.events limit 1),'Dan','Fletcher','collect')->>'outcome';
select platform.sign_in_returning_visitor((select id from platform.events limit 1),(select id from platform.visitors where temporary_number='V00005'))->>'outcome';
select platform.search_returning_visitors('fletch')->'visitors'->0->>'temporary_number';
select platform.undo_visitor_sign_in((select max(id) from platform.event_visitors))->>'outcome';
select jsonb_array_length(platform.event_visitor_list((select id from platform.events limit 1))->'visitors') visitors_on_list;
\echo 6 KALA admin blocked
select pg_temp.as_user('00000000-0000-0000-0000-000000000004') \g /dev/null
select platform.scan_member('62348', (select id from platform.events limit 1))->>'outcome' as kala_scan;
select platform.event_roster((select id from platform.events limit 1))->>'outcome' as kala_roster;
select platform.scan_member('62348')->>'outcome' as kala_scan_noevent;
