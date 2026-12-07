\set ON_ERROR_STOP 0
insert into auth.users values
 ('00000000-0000-0000-0000-000000000001','president@wasra.au',now(),null),
 ('00000000-0000-0000-0000-000000000002','captain@wasps.club',now(),null),
 ('00000000-0000-0000-0000-000000000003','member@x.com',now(),null),
 ('00000000-0000-0000-0000-000000000004','KALA-admin@x.com',now(),null);
insert into platform.people (wasra_number, first_name, surname) values (100,'Alice','Ames'),(200,'Bob','Brown');
insert into platform.people_private (person_id, email) select id, 'secret@x' from platform.people;
insert into platform.member_accounts values ('00000000-0000-0000-0000-000000000003', (select id from platform.people where wasra_number=200), now());
insert into platform.club_memberships (person_id, organiser_id, is_home) select p.id, o.id, true from platform.people p, platform.organisers o where p.wasra_number=100 and o.code='WASPS';
insert into platform.staff_roles (organiser_id,email,role) select id,'kala-admin@x.com','admin' from platform.organisers where code='KALA';

create or replace function pg_temp.as_user(uid text, email text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub',uid,'email',email)::text, false) $$;

set role authenticated;
\echo '--- anon-ish (no login): people visible'
select pg_temp.as_user('', '');  select count(*) from platform.people;
\echo '--- president: access, people, private'
select pg_temp.as_user('00000000-0000-0000-0000-000000000001','President@WASRA.au');
select platform.my_access()->>'association_admin', (select count(*) from platform.people), (select count(*) from platform.people_private);
select platform.claim_my_roles();
\echo '--- captain (WASPS admin): people, private (only WASPS member), can edit people?'
select pg_temp.as_user('00000000-0000-0000-0000-000000000002','captain@wasps.club');
select (select count(*) from platform.people), (select count(*) from platform.people_private);
update platform.people set surname='X' where wasra_number=100; select surname from platform.people where wasra_number=100;
\echo '--- captain edits WASPS settings (allowed) and KALA settings (blocked)'
update platform.organiser_settings set settings = settings || '{"t":1}' where organiser_id=(select id from platform.organisers where code='WASPS');
select count(*) from platform.organiser_settings where settings ? 't';
update platform.organiser_settings set settings = settings || '{"t":1}' where organiser_id=(select id from platform.organisers where code='KALA');
\echo '--- captain tries to make himself WASRA admin (must fail)'
insert into platform.staff_roles (organiser_id,email,role) select id,'captain@wasps.club','admin' from platform.organisers where code='WASRA';
\echo '--- KALA admin: private of WASPS member (expect 0)'
select pg_temp.as_user('00000000-0000-0000-0000-000000000004','kala-admin@x.com');
select count(*) from platform.people_private;
\echo '--- member: sees only self, no private, no settings'
select pg_temp.as_user('00000000-0000-0000-0000-000000000003','member@x.com');
select (select string_agg(wasra_number::text, ',') from platform.people), (select count(*) from platform.people_private), (select count(*) from platform.organiser_settings), (select count(*) from platform.staff_roles);
\echo '--- member tries to link to another person (must fail)'
insert into platform.member_accounts values ('00000000-0000-0000-0000-000000000003',1,now());
reset role;
select email, user_id is not null as attached from platform.staff_roles order by 1;
insert into auth.users values ('00000000-0000-0000-0000-000000000009','president@wasra.au',null,null);
set role authenticated;
select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-000000000009","email":"president@wasra.au"}',false);
select 'unconfirmed admin?', platform.is_association_admin(), platform.claim_my_roles()->>'outcome';
reset role; update auth.users set email_confirmed_at=now(); set role authenticated;
select 'confirmed admin?', platform.is_association_admin();
