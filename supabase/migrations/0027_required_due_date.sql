-- ============================================================================
-- Chore App — 0027 required_due_date(): the Spawn button's due date in the
-- household's time zone
--
-- A required chore is due at 23:59:59.999 local time on its due day: today for
-- end_of_day, the coming Sunday for end_of_week (0 = Sunday, as in 0024).
-- spawn_recurring() (0024) already reads that day in households.timezone. The
-- backend's manual spawn computed it from the server's own clock instead, so
-- on a UTC host a hand-spawned chore came due hours early.
--
-- This function gives the backend the same instant spawn_recurring() writes,
-- computed in the database where the time zone rules live. It reads the
-- caller's own household under RLS (security invoker), so it answers only for
-- a signed-in member and returns null for anyone else.
-- ============================================================================

create or replace function chore.required_due_date(
  p_due_type text,
  p_now      timestamptz default now()
)
returns timestamptz
language sql stable set search_path = '' as $$
  select ((d.local_day
           + case when p_due_type = 'end_of_week'
                  then (7 - extract(dow from d.local_day)::int) % 7 else 0 end
           + 1)::timestamp at time zone h.timezone) - interval '1 millisecond'
    from chore.households h
    cross join lateral (select (p_now at time zone h.timezone)::date as local_day) d
   where h.id = chore.app_household_id()
     and p_due_type in ('end_of_day', 'end_of_week')
$$;

revoke execute on function chore.required_due_date(text, timestamptz) from public, anon;
grant execute on function chore.required_due_date(text, timestamptz) to authenticated, service_role;
