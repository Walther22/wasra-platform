\set ON_ERROR_STOP 0
insert into auth.users values ('00000000-0000-0000-0000-000000000005','paul@x.com',now(),null) on conflict do nothing;
insert into platform.member_accounts values ('00000000-0000-0000-0000-000000000005', (select id from platform.people where wasra_number=62348), now()) on conflict do nothing;
create or replace function pg_temp.as_user(uid text) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub',uid)::text, false) $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002') \g /dev/null
\echo --- score sheet and save (event Next Thursday has Paul E 50m Benchrest + visitor P)
select jsonb_array_length(platform.event_score_sheet((select id from platform.events where name='Next Thursday'))->'entries') sheet_rows;
update platform.entries set championship_score_eligible = true where wasra_number_snapshot=62348;
select platform.save_event_scores((select id from platform.events where name='Next Thursday'),
  (select jsonb_agg(jsonb_build_object('weekly_entry_id', en.id, 'detail', d, 'score', case when en.target_type='E' then 248.3 + d else 240 + d end, 'inners', 10+d))
   from platform.entries en, generate_series(1,4) d where en.event_id=(select id from platform.events where name='Next Thursday')), 'meyton')->>'outcome';
select platform.save_event_scores((select id from platform.events where name='Next Thursday'),
  (select jsonb_agg(jsonb_build_object('weekly_entry_id', en.id, 'detail', d, 'score', 250, 'inners', 12))
   from platform.entries en, generate_series(1,1) d where en.wasra_number_snapshot=62348 and en.event_id=(select id from platform.events where name='Next Thursday')), 'manual')->>'changed' as changed;
select platform.save_event_scores((select id from platform.events where name='Next Thursday'), '[{"weekly_entry_id":1,"detail":9,"score":10}]', 'manual')->>'outcome' as bad_row;
select platform.delete_event_score((select id from platform.events where name='Next Thursday'), (select id from platform.entries where wasra_number_snapshot=900002), 4)->>'outcome';
\echo --- results
select platform.weekly_results((select id from platform.events where name='Next Thursday'))->'rows'->0->>'best' as best, platform.weekly_results((select id from platform.events where name='Next Thursday'))->'rows'->0->>'championship' as champ, platform.weekly_results((select id from platform.events where name='Next Thursday'))->'rows'->1->>'championship' as visitor_champ;
select jsonb_array_length(platform.score_events((select id from platform.organisers where code='WASPS'))->'events') score_events;
select platform.club_monthly_averages((select id from platform.organisers where code='WASPS'))->'rows'->0->>'avg' avg;
\echo --- championship (season 2027 1 Feb-30 Nov; event is Dec 2026 so expect empty), then move event into season
select jsonb_array_length(platform.season_standings((select id from platform.organisers where code='WASPS'), 2027)->'standings_50m') s50_before;
reset role; update platform.events set event_date='2027-03-04' where name='Next Thursday'; set role authenticated;
select platform.season_standings((select id from platform.organisers where code='WASPS'), 2027)->'standings_50m'->0->>'total' s50_total;
\echo --- member my_scores
select pg_temp.as_user('00000000-0000-0000-0000-000000000005') \g /dev/null
select jsonb_array_length(platform.my_scores()->'scores') my_scores, platform.my_scores()->'scores'->0->>'place' place;
select platform.event_score_sheet((select id from platform.events where name='Next Thursday'))->>'outcome' member_sheet;
select count(*) from platform.score_details;
