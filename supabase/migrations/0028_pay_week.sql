-- ============================================================================
-- Chore App — 0028 pay_week(): the weekly pay gate's week in the household's
-- time zone
--
-- A pay week runs from Monday 00:00 to the next Monday 00:00, local time
-- (SPEC §3a). The backend worked those bounds out from its own clock, so on a
-- UTC host the week started and ended hours early and a chore approved late on
-- Sunday evening counted toward the next week. Same fix as 0027: let the
-- database compute it from households.timezone.
--
-- p_day picks the week containing that local date; null means the current
-- week at p_now. The window is half-open: starts_at <= t < ends_at. It reads
-- the caller's own household under RLS (security invoker), so it returns no
-- row for anyone who isn't a signed-in member.
-- ============================================================================

create or replace function chore.pay_week(
  p_day date        default null,
  p_now timestamptz default now()
)
returns table (week_start date, starts_at timestamptz, ends_at timestamptz)
language sql stable set search_path = '' as $$
  select w.monday,
         w.monday::timestamp at time zone h.timezone,
         (w.monday + 7)::timestamp at time zone h.timezone
    from chore.households h
    cross join lateral (
      select coalesce(p_day, (p_now at time zone h.timezone)::date) as local_day
    ) d
    cross join lateral (
      select d.local_day - (extract(isodow from d.local_day)::int - 1) as monday
    ) w
   where h.id = chore.app_household_id()
$$;

revoke execute on function chore.pay_week(date, timestamptz) from public, anon;
grant execute on function chore.pay_week(date, timestamptz) to authenticated, service_role;
