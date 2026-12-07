-- WASRA platform – 003: financial year names and full club names
--
-- Financial years follow the Access FY table: ID 1 = 2024/2025, 2 = 2025/2026,
-- 3 = 2026/2027, and so on (the year starts 1 July and ends 30 June).
-- Access shows IDs 4+ as "2024/2028", "2024/2029" ...; those labels are typing slips,
-- so the platform works the name out from the ID instead.
--
-- Run after 002. Safe to run more than once.

begin;

-- Name and dates for a year ID (1 = 2024/2025).
create or replace function platform.financial_year_label(p_id bigint)
returns text
language sql
immutable
set search_path = ''
as $$
    select (2023 + p_id)::text || '/' || (2024 + p_id)::text
$$;

create or replace function platform.financial_year_start(p_id bigint)
returns date
language sql
immutable
set search_path = ''
as $$
    select make_date((2023 + p_id)::integer, 7, 1)
$$;

-- Years still carrying the placeholder name get their real name and dates.
update platform.financial_years
set label = platform.financial_year_label(id),
    starts_on = platform.financial_year_start(id),
    ends_on = (platform.financial_year_start(id) + interval '1 year' - interval '1 day')::date
where label = 'Year ' || id;

-- Years added by later copy runs get the right name straight away.
create or replace function platform.name_new_financial_year()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if new.label is null or new.label = 'Year ' || new.id then
        new.label := platform.financial_year_label(new.id);
    end if;
    new.starts_on := coalesce(new.starts_on, platform.financial_year_start(new.id));
    new.ends_on := coalesce(new.ends_on, (platform.financial_year_start(new.id) + interval '1 year' - interval '1 day')::date);
    return new;
end;
$$;

drop trigger if exists financial_years_name on platform.financial_years;
create trigger financial_years_name before insert on platform.financial_years
    for each row execute function platform.name_new_financial_year();

-- Full club names from ClubT.
update platform.organisers set name = 'Subiaco Smallbore Rifle Club'
where code = 'SUBI' and name = 'Subiaco';
update platform.organisers set name = 'Donnybrook Smallbore Rifle Club'
where code = 'DONNY' and name = 'Donnybrook';

revoke all on function platform.financial_year_label(bigint), platform.financial_year_start(bigint) from public, anon;
grant execute on function platform.financial_year_label(bigint), platform.financial_year_start(bigint) to authenticated, service_role;

commit;
