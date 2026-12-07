-- WASRA platform – 009: scores, results, My scores, monthly averages and championship
--
-- The WASPS score functions for many organisers. Scores are entered per entry per detail
-- (Meyton import or manual). Results and standings are per organiser; My scores covers
-- every organiser a member has shot with.
--
-- Run after 008. Safe to run more than once.

begin;

-- One row per score with everything the results need. Read only through the functions below.
create or replace view platform.score_details as
select s.id, s.event_id, e.organiser_id, e.event_date, s.entry_id, en.weid,
       coalesce(p.wasra_number, en.wasra_number_snapshot) as wasra,
       coalesce(nullif(platform.display_name(en.person_id), ''),
                nullif(btrim(concat_ws(' ', en.first_name_snapshot, en.surname_snapshot)), ''),
                en.entry_name) as name,
       lower(btrim(en.distance)) as distance,
       coalesce(nullif(cm.shooting_class, ''), nullif(btrim(en.shooting_class_snapshot), ''), 'Unknown') as class_name,
       en.position,
       upper(left(coalesce(en.target_type, ''), 1)) as target_type,
       en.championship_score_eligible as eligible,
       s.detail, s.score, s.inners, s.source
from platform.scores s
join platform.events e on e.id = s.event_id
join platform.entries en on en.id = s.entry_id
left join platform.people p on p.id = en.person_id
left join platform.class_mappings cm on cm.id = en.class_mapping_id;

revoke all on platform.score_details from public, anon, authenticated;
grant select on platform.score_details to service_role;

-- ---------------------------------------------------------------------------
-- Entering scores (admins and organisers of the event's organiser)
-- ---------------------------------------------------------------------------
create or replace function platform.event_score_sheet(p_event_id bigint)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_event platform.events%rowtype;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may enter scores.');
    end if;
    select * into v_event from platform.events where id = p_event_id;
    if v_event.id is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;
    return jsonb_build_object('outcome', 'ok', 'event_id', v_event.id, 'event_date', v_event.event_date,
        'detail_count', v_event.detail_count,
        'entries', coalesce((
            select jsonb_agg(x order by x.distance, x.name)
            from (
                select en.id as weekly_entry_id, en.weid, en.wasra_number_snapshot as wasra,
                       coalesce(nullif(btrim(concat_ws(' ', en.first_name_snapshot, en.surname_snapshot)), ''), en.entry_name) as name,
                       lower(btrim(en.distance)) as distance,
                       coalesce(nullif(cm.shooting_class, ''), nullif(btrim(en.shooting_class_snapshot), ''), 'Unknown') as class_name,
                       upper(left(coalesce(en.target_type, ''), 1)) as target_type,
                       en.championship_score_eligible as eligible, en.attendance_status,
                       (select jsonb_object_agg(ba.detail_number::text, ba.bay_number)
                          from platform.bay_assignments ba where ba.entry_id = en.id) as bays,
                       (select jsonb_object_agg(s.detail::text, jsonb_build_object('score', s.score, 'inners', s.inners, 'source', s.source))
                          from platform.scores s where s.entry_id = en.id) as scores
                from platform.entries en
                left join platform.class_mappings cm on cm.id = en.class_mapping_id
                where en.event_id = v_event.id and en.attendance_status <> 'withdrawn'
            ) x), '[]'::jsonb));
end;
$$;

-- Rows: [{weekly_entry_id, detail, score, inners?, meyton_list?, shot_at?}, ...]. All or nothing.
create or replace function platform.save_event_scores(p_event_id bigint, p_rows jsonb, p_source text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_details integer;
    v_bad integer;
    v_added integer;
    v_changed integer;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may save scores.');
    end if;
    if p_source not in ('meyton', 'manual') then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Unknown score source.');
    end if;
    select detail_count into v_details from platform.events where id = p_event_id;
    if v_details is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'Event not found.');
    end if;
    if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'No scores were supplied.');
    end if;
    if jsonb_array_length(p_rows) > 2000 then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'Too many rows for one event.');
    end if;

    drop table if exists pg_temp._in;
    create temp table _in on commit drop as
    select (x ->> 'weekly_entry_id')::bigint as entry_id,
           (x ->> 'detail')::smallint as detail,
           round((x ->> 'score')::numeric, 2) as score,
           nullif(x ->> 'inners', '')::integer as inners,
           nullif(x ->> 'meyton_list', '') as meyton_list,
           nullif(x ->> 'shot_at', '')::timestamptz as shot_at
    from jsonb_array_elements(p_rows) x;

    select count(*) into v_bad
    from pg_temp._in i
    left join platform.entries en on en.id = i.entry_id and en.event_id = p_event_id
    where en.id is null or i.detail is null or i.detail < 1 or i.detail > v_details
       or i.score is null or i.score < 0 or i.score > 1000
       or (i.inners is not null and (i.inners < 0 or i.inners > 200));
    if v_bad > 0 then
        return jsonb_build_object('outcome', 'invalid_request',
            'message', v_bad || ' row(s) are not entries of this event or have an invalid detail or score. Nothing was saved.');
    end if;
    if exists (select 1 from pg_temp._in group by entry_id, detail having count(*) > 1) then
        return jsonb_build_object('outcome', 'invalid_request', 'message', 'The same entry and detail appears twice. Nothing was saved.');
    end if;

    select count(*) into v_changed from pg_temp._in i
    join platform.scores s on s.entry_id = i.entry_id and s.detail = i.detail
    where s.score is distinct from i.score or s.inners is distinct from i.inners;
    select count(*) into v_added from pg_temp._in i
    where not exists (select 1 from platform.scores s where s.entry_id = i.entry_id and s.detail = i.detail);

    insert into platform.scores (event_id, entry_id, detail, score, inners, source, meyton_list, shot_at)
    select p_event_id, entry_id, detail, score, inners, p_source, meyton_list, shot_at from pg_temp._in
    on conflict (entry_id, detail) do update
    set score = excluded.score, inners = excluded.inners, source = excluded.source,
        meyton_list = coalesce(excluded.meyton_list, platform.scores.meyton_list),
        shot_at = coalesce(excluded.shot_at, platform.scores.shot_at),
        entered_by = auth.uid(), entered_at = now()
    where platform.scores.score is distinct from excluded.score
       or platform.scores.inners is distinct from excluded.inners;

    return jsonb_build_object('outcome', 'saved', 'added', v_added, 'changed', v_changed,
        'unchanged', jsonb_array_length(p_rows) - v_added - v_changed);
end;
$$;

create or replace function platform.delete_event_score(p_event_id bigint, p_weekly_entry_id bigint, p_detail integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    if not platform.can_for_event(p_event_id, array['admin', 'organiser']) then
        return jsonb_build_object('outcome', 'not_authorised', 'message', 'Only an administrator or organiser may remove scores.');
    end if;
    delete from platform.scores where event_id = p_event_id and entry_id = p_weekly_entry_id and detail = p_detail;
    get diagnostics n = row_count;
    return jsonb_build_object('outcome', case when n > 0 then 'deleted' else 'not_found' end);
end;
$$;

-- ---------------------------------------------------------------------------
-- Results (anyone signed in, as in WASPS)
-- ---------------------------------------------------------------------------
create or replace function platform.score_events(p_organiser_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when auth.uid() is null then jsonb_build_object('outcome', 'not_signed_in')
    else jsonb_build_object('outcome', 'ok', 'events', coalesce((
        select jsonb_agg(jsonb_build_object('id', x.id, 'event_date', x.event_date, 'name', x.name, 'scores', x.n)
                         order by x.event_date desc)
        from (select e.id, e.event_date, e.name, count(s.id) as n
              from platform.events e join platform.scores s on s.event_id = e.id
              where e.organiser_id = p_organiser_id and not e.is_test
              group by e.id) x), '[]'::jsonb))
    end
$$;

create or replace function platform.weekly_results(p_event_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when auth.uid() is null then jsonb_build_object('outcome', 'not_signed_in')
    else jsonb_build_object('outcome', 'ok',
        'event_date', (select event_date from platform.events where id = p_event_id),
        'event_name', (select name from platform.events where id = p_event_id),
        'organiser_id', (select organiser_id from platform.events where id = p_event_id),
        'rows', coalesce((
            select jsonb_agg(r order by r.distance, r.class_name, r.best desc, r.name)
            from (
                select d.entry_id as weekly_entry_id, d.wasra, d.name, d.distance, d.class_name, d.target_type, d.position,
                       -- 50m paper never counts towards the championship.
                       (d.eligible and (d.distance <> '50m' or d.target_type = 'E')) as championship,
                       jsonb_object_agg(d.detail::text, jsonb_build_object('score', d.score, 'inners', d.inners)) as details,
                       array_agg(d.score order by d.score desc, coalesce(d.inners, 0) desc) as ordered,
                       max(d.score) as best, sum(d.score) as total, count(*) as shot
                from platform.score_details d
                where d.event_id = p_event_id
                group by d.entry_id, d.wasra, d.name, d.distance, d.class_name, d.target_type, d.position, d.eligible
            ) r), '[]'::jsonb))
    end
$$;

create or replace function platform.club_monthly_averages(p_organiser_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when auth.uid() is null then jsonb_build_object('outcome', 'not_signed_in')
    else jsonb_build_object('outcome', 'ok', 'rows', coalesce((
        select jsonb_agg(jsonb_build_object('month', m, 'distance', distance, 'class_name', class_name,
                   'target_type', target_type, 'avg', avg_score, 'best', best, 'scores', n, 'shooters', shooters)
               order by m, distance, class_name)
        from (
            select to_char(date_trunc('month', d.event_date), 'YYYY-MM') as m, d.distance, d.class_name, d.target_type,
                   round(avg(d.score), 2) as avg_score, max(d.score) as best, count(*) as n, count(distinct d.wasra) as shooters
            from platform.score_details d
            join platform.events e on e.id = d.event_id
            where d.organiser_id = p_organiser_id and not e.is_test
            group by 1, 2, 3, 4
        ) x), '[]'::jsonb))
    end
$$;

create or replace function platform.my_scores()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_wasra integer;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;
    select p.wasra_number into v_wasra from platform.people p where p.id = platform.my_person_id();
    if v_wasra is null then
        return jsonb_build_object('outcome', 'not_linked');
    end if;
    return jsonb_build_object('outcome', 'ok', 'wasra', v_wasra,
        'seasons', coalesce((
            select jsonb_agg(jsonb_build_object('organiser_id', ss.organiser_id, 'organiser_code', o.code,
                       'season', ss.season, 'starts_on', ss.starts_on, 'ends_on', ss.ends_on,
                       'best_50m', ss.best_50m, 'best_90m', ss.best_90m) order by o.code, ss.season)
            from platform.score_seasons ss join platform.organisers o on o.id = ss.organiser_id), '[]'::jsonb),
        'scores', coalesce((
            select jsonb_agg(jsonb_build_object(
                     'event_date', d.event_date, 'organiser_id', d.organiser_id, 'distance', d.distance,
                     'class_name', d.class_name, 'target_type', d.target_type, 'eligible', d.eligible,
                     'detail', d.detail, 'score', d.score, 'inners', d.inners,
                     'field_avg', f.avg_score, 'field_best', f.best_score, 'field_n', f.n, 'place', f.place)
                   order by d.event_date, d.detail)
            from platform.score_details d
            left join lateral (
                select round(avg(o.score), 2) as avg_score, max(o.score) as best_score, count(*) as n,
                       1 + count(*) filter (where o.score > d.score) as place
                from platform.score_details o
                where o.event_id = d.event_id and o.distance = d.distance
                  and o.class_name = d.class_name and o.target_type = d.target_type
            ) f on true
            where d.wasra = v_wasra), '[]'::jsonb));
end;
$$;

-- Championship: best N at 50m (electronic only) and best M at 90m, dual = both added; only
-- entries marked for the championship count. Ties: 90m and dual on inners.
create or replace function platform.season_standings(p_organiser_id bigint, p_season integer)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_s platform.score_seasons%rowtype;
    v_result jsonb;
begin
    if auth.uid() is null then
        return jsonb_build_object('outcome', 'not_signed_in');
    end if;
    select * into v_s from platform.score_seasons where organiser_id = p_organiser_id and season = p_season;
    if v_s.season is null then
        return jsonb_build_object('outcome', 'not_found', 'message', 'No season set up for ' || p_season || '.');
    end if;

    with counted as (
        select d.* from platform.score_details d
        join platform.events e on e.id = d.event_id and not e.is_test
        where d.organiser_id = p_organiser_id
          and d.event_date between v_s.starts_on and v_s.ends_on
          and d.eligible and d.wasra is not null
          and d.distance in ('50m', '90m')
          and (d.distance = '90m' or d.target_type = 'E')
    ),
    ranked as (
        select c.*, row_number() over (partition by wasra, class_name, distance
                                       order by score desc, coalesce(inners, 0) desc, event_date, detail) as pos
        from counted c
    ),
    best as (
        select wasra as wasra_number, class_name, distance, max(name) as display_name,
               count(*) as counted, sum(score) as total, coalesce(sum(inners), 0) as inners,
               array_agg(score order by score desc, event_date) as scores
        from ranked
        where (distance = '50m' and pos <= v_s.best_50m) or (distance = '90m' and pos <= v_s.best_90m)
        group by wasra, class_name, distance
    ),
    s50 as (
        select class_name, wasra_number, display_name, counted, total, scores,
               rank() over (partition by class_name order by total desc) as rnk
        from best where distance = '50m'
    ),
    s90 as (
        select class_name, wasra_number, display_name, counted, total, inners, scores,
               rank() over (partition by class_name order by total desc, inners desc) as rnk
        from best where distance = '90m'
    ),
    dual as (
        select a.class_name, a.wasra_number, a.display_name, a.counted as n50, b.counted as n90,
               a.total as total50, b.total as total90, b.inners, a.total + b.total as total,
               rank() over (partition by a.class_name order by a.total + b.total desc, b.inners desc) as rnk
        from s50 a join s90 b on a.wasra_number = b.wasra_number and a.class_name = b.class_name
    )
    select jsonb_build_object(
        'outcome', 'ok', 'organiser_id', p_organiser_id, 'season', p_season,
        'starts_on', v_s.starts_on, 'ends_on', v_s.ends_on, 'best_50m', v_s.best_50m, 'best_90m', v_s.best_90m,
        'last_night', (select max(event_date) from counted),
        'standings_50m', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'counted', counted, 'total', total, 'scores', scores) order by class_name, rnk, display_name) from s50), '[]'::jsonb),
        'standings_90m', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'counted', counted, 'total', total, 'inners', inners, 'scores', scores) order by class_name, rnk, display_name) from s90), '[]'::jsonb),
        'standings_dual', coalesce((select jsonb_agg(jsonb_build_object('class', class_name, 'rank', rnk, 'wasra', wasra_number,
            'name', display_name, 'n50', n50, 'n90', n90, 'total50', total50, 'total90', total90, 'inners', inners, 'total', total)
            order by class_name, rnk, display_name) from dual), '[]'::jsonb)
    ) into v_result;
    return v_result;
end;
$$;

do $do$
declare
    f text;
begin
    foreach f in array array[
        'platform.event_score_sheet(bigint)', 'platform.save_event_scores(bigint, jsonb, text)',
        'platform.delete_event_score(bigint, bigint, integer)', 'platform.score_events(bigint)',
        'platform.weekly_results(bigint)', 'platform.club_monthly_averages(bigint)', 'platform.my_scores()',
        'platform.season_standings(bigint, integer)']
    loop
        execute format('revoke all on function %s from public, anon', f);
        execute format('grant execute on function %s to authenticated, service_role', f);
    end loop;
end
$do$;

commit;
