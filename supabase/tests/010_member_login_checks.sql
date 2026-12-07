\set ON_ERROR_STOP 0
insert into auth.users values ('00000000-0000-0000-0000-000000000006','adrian@x.com',now(),null),('00000000-0000-0000-0000-000000000007','unconf@x.com',null,null) on conflict do nothing;
create or replace function pg_temp.as_user(uid text) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub',uid)::text, false) $$;
set role authenticated;
\echo --- member linking: unconfirmed, not on list, wrong surname, then allowed
select pg_temp.as_user('00000000-0000-0000-0000-000000000007') \g /dev/null
select platform.link_member_account('62333','La Macchia')->>'outcome';
select pg_temp.as_user('00000000-0000-0000-0000-000000000006') \g /dev/null
select platform.link_member_account('62333','La Macchia')->>'outcome';
select platform.link_member_account('62333','Smith')->>'outcome';
reset role; insert into platform.member_login_allowlist (wasra_number) values (62333); set role authenticated;
select platform.link_member_account('62333','lamacchia')->>'outcome', platform.member_portal_status()->>'wasra_number';
select platform.link_member_account('62333','La Macchia')->>'outcome';
\echo --- reports: captain (admin) yes, member no
select pg_temp.as_user('00000000-0000-0000-0000-000000000002') \g /dev/null
select count(*) from platform.get_sign_in_report((select id from platform.events where name='Thursday night'));
select report_type, count(*) from platform.get_wapol_attendance_report((select id from platform.events where name='Thursday night')) group by 1 order by 1;
select pg_temp.as_user('00000000-0000-0000-0000-000000000006') \g /dev/null
select count(*) from platform.get_sign_in_report((select id from platform.events limit 1));
select count(*) from platform.member_login_allowlist;
