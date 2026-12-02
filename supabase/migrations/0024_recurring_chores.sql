-- ============================================================================
-- Chore App — 0024 recurring chores
--
-- A chore template can repeat on chosen days of the week, every week or every
-- 2-4 weeks. The schedule lives in the recurrence / recurrence_config columns
-- 0001 created and nothing used until now: recurrence = 'weekly' with
--   recurrence_config = {"days": [1, 3, 5]}                  every Mon, Wed, Fri
--   recurrence_config = {"days": [6], "every": 2, "start": "2026-12-05"}
--                                       every other Saturday from 2026-12-05
-- (0 = Sunday, matching extract(dow)), or recurrence = 'once' with no config.
-- "start" is optional when every is 1; nothing spawns before it. When every > 1
-- it is required, and the "on" weeks are the start date's week (Monday to
-- Sunday, as date_trunc('week') counts) and every Nth week after it.
--
-- spawn_recurring() creates each day's instances and pg_cron runs it every 15
-- minutes, inside the database, so it keeps working while the backend sleeps.
--   - required: a fresh ASSIGNED instance for the template's kid, due at the end
--     of that local day (or the end of the local week, Sunday).
--   - paid: a fresh OPEN instance, unless an OPEN copy of that chore is still
--     waiting in the pool (no piling up).
-- "Today" is the household's local date, so households gets a timezone.
--
-- Idempotent by construction: every spawned instance is stamped with the local
-- date it is for (spawned_for), and (chore_id, spawned_for) is unique, so a
-- rerun or the next 15-minute tick cannot create a second copy. Manual spawns
-- leave spawned_for null, and nulls never collide.
--
-- Only the scheduler runs it: execute is revoked from every API role.
--
-- Turning on pg_cron is project-wide; the job is still namespaced
-- (chore-spawn-recurring, calling a chore.* function) in case the project is
-- ever shared again.
-- ============================================================================

set search_path = chore, public;

-- ---------------------------------------------------------------------------
-- households.timezone — the IANA zone "today" and "end of day" are read in.
-- America/Chicago matches the backend's TZ. A trigger rejects a name Postgres
-- doesn't know: parents can update households under RLS, and one bad zone
-- would otherwise make every scheduled run fail for every household.
-- ---------------------------------------------------------------------------
alter table chore.households
  add column timezone text not null default 'America/Chicago';

create or replace function chore.households_check_timezone()
returns trigger language plpgsql set search_path = '' as $$
begin
  perform now() at time zone new.timezone;
  return new;
exception when invalid_parameter_value then
  raise exception 'unknown time zone: %', new.timezone
    using errcode = 'check_violation';
end;
$$;

create trigger households_check_timezone
  before insert or update of timezone on chore.households
  for each row execute function chore.households_check_timezone();

-- ---------------------------------------------------------------------------
-- chores: a repeating chore has 1-7 valid days, an optional whole "every" of
-- 1-4, and a "start" date (required when every > 1); no other keys. A one-time
-- chore has no config. 'daily' and 'custom' (0001) stay unused: every day is
-- days 0-6.
-- coalesce: a check that evaluates to null passes, and a missing config would
-- make every term below null. The start regex and chores_recurrence_start
-- together keep spawn_recurring()'s ::date cast from ever failing on a stored
-- row, since one bad row would stop every household's run.
-- ---------------------------------------------------------------------------
alter table chore.chores
  add constraint chores_recurrence_days check (coalesce(
    (recurrence = 'once' and recurrence_config is null)
    or (
      recurrence = 'weekly'
      and jsonb_typeof(recurrence_config) = 'object'
      and recurrence_config - 'days' - 'every' - 'start' = '{}'::jsonb
      and jsonb_typeof(recurrence_config -> 'days') = 'array'
      and jsonb_array_length(recurrence_config -> 'days') between 1 and 7
      and not (recurrence_config @? '$.days[*] ? (@.type() != "number" || @ < 0 || @ > 6 || @ != @.floor())')
      and (not recurrence_config ? 'every' or (
        jsonb_typeof(recurrence_config -> 'every') = 'number'
        and (recurrence_config ->> 'every')::numeric in (1, 2, 3, 4)))
      and (not recurrence_config ? 'start' or (
        jsonb_typeof(recurrence_config -> 'start') = 'string'
        and recurrence_config ->> 'start' ~ '^\d{4}-\d{2}-\d{2}$'))
      and (coalesce((recurrence_config ->> 'every')::numeric, 1) = 1
           or recurrence_config ? 'start')
    ),
    false));

-- A real calendar date: 2026-02-31 passes the regex above, but its cast here
-- fails, so the write is refused (with the cast's 22008, not 23514).
alter table chore.chores
  add constraint chores_recurrence_start check (
    (recurrence_config ->> 'start')::date is not null
    or recurrence_config ->> 'start' is null);

-- ---------------------------------------------------------------------------
-- chore_instances.spawned_for — the local date a scheduled spawn is for.
-- ---------------------------------------------------------------------------
alter table chore.chore_instances
  add column spawned_for date;

alter table chore.chore_instances
  add constraint instances_one_spawn_per_day unique (chore_id, spawned_for);

-- ---------------------------------------------------------------------------
-- spawn_recurring() — create today's instances for every repeating template.
-- p_now exists for the tests; the scheduler always uses now(). Returns how many
-- instances it created.
-- ---------------------------------------------------------------------------
create or replace function chore.spawn_recurring(p_now timestamptz default now())
returns int
language plpgsql set search_path = '' as $$
declare
  n int;
begin
  insert into chore.chore_instances
    (household_id, chore_id, state, assigned_to, due_date, gates_pay,
     value_cents_snapshot, spawned_for)
  select t.household_id,
         t.id,
         case when t.chore_type = 'required' then 'ASSIGNED' else 'OPEN' end::chore.instance_state,
         case when t.chore_type = 'required' then t.assigned_kid_id end,
         -- 23:59:59.999 local on the due day, the same instant the Spawn button uses.
         case when t.chore_type = 'required' then
           ((t.local_day
             + case when t.due_type = 'end_of_week' then (7 - t.local_dow) % 7 else 0 end
             + 1)::timestamp at time zone t.timezone) - interval '1 millisecond'
         end,
         t.chore_type = 'required' and t.gates_pay,
         case when t.chore_type = 'required' then 0 else t.value_cents end,
         t.local_day
    from (
      select c.*, h.timezone, d.local_day, extract(dow from d.local_day)::int as local_dow,
             (c.recurrence_config ->> 'start')::date as start_day,
             coalesce((c.recurrence_config ->> 'every')::numeric::int, 1) as every_weeks
        from chore.chores c
        join chore.households h on h.id = c.household_id
        cross join lateral (select (p_now at time zone h.timezone)::date as local_day) d
       where c.active
         and c.recurrence = 'weekly'
    ) t
   where t.recurrence_config -> 'days' @> to_jsonb(t.local_dow)
     and (t.start_day is null or t.local_day >= t.start_day)
     -- an "on" week: whole weeks since the start date's week divide by every.
     -- date - date is whole days, and both are Mondays, so / 7 is exact.
     and ((date_trunc('week', t.local_day)::date
           - date_trunc('week', coalesce(t.start_day, t.local_day))::date) / 7)
         % t.every_weeks = 0
     and (
       (t.chore_type = 'required' and t.assigned_kid_id is not null)
       or (t.chore_type = 'paid' and not exists (
             select 1 from chore.chore_instances i
              where i.chore_id = t.id and i.state = 'OPEN'))
     )
  on conflict (chore_id, spawned_for) do nothing;

  get diagnostics n = row_count;
  return n;
end;
$$;

-- Postgres grants execute to PUBLIC by default; the API roles must not have it.
revoke execute on function chore.spawn_recurring(timestamptz) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- The schedule. Every 15 minutes, so a new local day is picked up within 15
-- minutes of midnight in any zone. cron.schedule() with an existing name
-- updates that job, so rerunning this file is safe.
-- ---------------------------------------------------------------------------
create extension if not exists pg_cron with schema pg_catalog;

select cron.schedule(
  'chore-spawn-recurring',
  '*/15 * * * *',
  $$select chore.spawn_recurring()$$
);
