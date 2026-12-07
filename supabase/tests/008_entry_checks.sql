\set ON_ERROR_STOP 0
create or replace function pg_temp.as_user(uid text) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub',uid)::text, false) $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002') \g /dev/null
select platform.create_calendar_event((select id from platform.organisers where code='WASPS'), (now() at time zone 'Australia/Perth')::date + 3, 'Next Thursday')->>'outcome';
select platform.set_entries_open((select id from platform.events where name='Next Thursday'), true)->>'outcome';
\echo --- public (anon) form
set role anon;
select set_config('request.jwt.claims','',false) \g /dev/null
select jsonb_array_length(platform.list_open_events('wasps')) open_events;
select jsonb_array_length(platform.entry_options((select (platform.list_open_events()->0->>'id')::bigint))->'classes') classes;
select platform.submit_entry((platform.list_open_events()->0->>'id')::bigint, false, '62348', '', 'Donohoe', 'Electronic', '50m', 'Benchrest', '', 'Range Officer')->>'outcome';
select platform.submit_entry((platform.list_open_events()->0->>'id')::bigint, false, '62348', '', 'Donohoe', 'Electronic', '50m', 'Benchrest', '')->>'outcome';
select platform.submit_entry((platform.list_open_events()->0->>'id')::bigint, false, '62348', '', 'Wrong', 'Electronic', '50m', 'Benchrest', '')->>'outcome';
select platform.submit_entry((platform.list_open_events()->0->>'id')::bigint, true, '', 'Vic', 'Visitor', 'Paper', '50m', 'Sporter (Competition Scores must be shot from prone position)', 'Prone')->>'outcome';
select count(*) from platform.entry_submissions;
select platform.list_event_entries(1);
\echo --- staff list, import with bays, start list
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002') \g /dev/null
select jsonb_array_length(platform.list_event_entries((select id from platform.events where name='Next Thursday'))->'entries') received, platform.list_event_entries((select id from platform.events where name='Next Thursday'))->'entries'->0->>'bay_lock' bay_lock;
select platform.import_event((select id from platform.events where name='Next Thursday'),
  '[{"wasra_number":"62348","first_name":"Paul","surname":"Donohoe","target_type":"E","distance":"50m","fkcid":14,"mcid":118,"shooting_class":"Benchrest","bays":{"1":22,"2":22,"3":22,"4":22}},
    {"wasra_number":"900002","first_name":"Vic","surname":"Visitor","target_type":"P","distance":"50m","shooting_class":"Sporter","d1":17}]',
  '[{"detail_number":1,"role":"Range Officer","wasra_number":"62348"}]')->>'outcome';
select platform.event_start_list((select id from platform.events where name='Next Thursday'))->'new_weids';
select platform.event_start_list((select id from platform.events where name='Next Thursday'))->'rows'->0->>'mcid' mcid;
select platform.next_weid((select id from platform.events where name='Next Thursday'))->>'max_weid';
select jsonb_array_length(platform.export_weids((select id from platform.organisers where code='WASPS'), current_date, current_date+30)->'rows') exported;
select jsonb_array_length(platform.list_class_mappings((select id from platform.organisers where code='WASPS'))->'mappings') class_list;
select platform.import_event(1, '[{"wasra_number":"62348","target_type":"E","distance":"50m","bays":{"9":1}}]')->>'outcome' as bad_detail;
