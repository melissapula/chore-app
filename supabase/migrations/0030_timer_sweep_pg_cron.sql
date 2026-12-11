-- ============================================================================
-- Chore App — 0030 the timer sweep runs in pg_cron
--
-- The per-minute timer sweep was a @Cron job in the NestJS backend. The backend
-- sleeps when idle (Render free tier), so the sweep only ran while someone had
-- the app open: lapsed claims stayed CLAIMED, overdue required chores never
-- went MISSED, and parents weren't told a finish-timer ran out. The database
-- never sleeps, so the sweep moves here (SPEC §4):
--
--   - chore-timer-sweep, every minute: sweep_timers() releases lapsed claims
--     back to OPEN and marks overdue ASSIGNED required chores MISSED. Pure SQL.
--   - chore-timer-dispatch, every minute: ping_timer_dispatch() asks the
--     backend to push "Timer expired" to the parents, but only when a
--     finish-timer has run out. The push must be signed with the VAPID key,
--     which only the backend holds, so this mirrors the reminder dispatch
--     (0026) and reuses its Vault secrets and shared-secret header. The
--     backend claims through claim_overdue_finish_timers().
--
-- Two jobs, so a pg_net or secret problem can never stop the state sweep.
-- 0021's lazy start-timer checks stay: they cover the minute between a
-- deadline passing and the next sweep.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- sweep_timers() — the state half. Returns how many rows each step changed.
-- Both steps filter on the current state, so a second run (or the old backend
-- sweep running alongside during the switch) changes nothing. p_now exists for
-- the tests; pg_cron passes nothing.
-- ---------------------------------------------------------------------------
create or replace function chore.sweep_timers(p_now timestamptz default now())
returns table (released integer, missed integer)
language plpgsql set search_path = '' as $$
begin
  -- A CLAIMED paid chore nobody started in time goes back to OPEN.
  update chore.chore_instances
     set state = 'OPEN', claimed_by = null, claimed_at = null, start_deadline = null
   where state = 'CLAIMED'
     and start_deadline < p_now;
  get diagnostics released = row_count;

  -- A required chore past its due date with no completion is MISSED.
  update chore.chore_instances
     set state = 'MISSED'
   where state = 'ASSIGNED'
     and due_date < p_now;
  get diagnostics missed = row_count;

  return next;
end;
$$;

-- ---------------------------------------------------------------------------
-- claim_overdue_finish_timers() — stamp every IN_PROGRESS instance whose
-- finish-timer ran out and that nobody has been told about, in the same UPDATE
-- that selects it, so two overlapping dispatches can't double-send. No state
-- change: the parent decides what to do (SPEC §4). A parent's "extend" resets
-- finish_notified_at (0013), so an extended timer is claimed again.
--
-- Rows whose deadline passed more than 24 hours ago are stamped but not
-- returned: a stale backlog (the first run after this migration, or a long
-- outage) is silenced instead of sending day-old "timer expired" pushes.
-- ---------------------------------------------------------------------------
create or replace function chore.claim_overdue_finish_timers(p_now timestamptz default now())
returns table (instance_id uuid, household_id uuid, title text)
language sql volatile set search_path = '' as $$
  with claimed as (
    update chore.chore_instances i
       set finish_notified_at = p_now
     where i.state = 'IN_PROGRESS'
       and i.finish_deadline < p_now
       and i.finish_notified_at is null
    returning i.id, i.household_id, i.chore_id, i.finish_deadline
  )
  select claimed.id, claimed.household_id, c.title
    from claimed
    join chore.chores c on c.id = claimed.chore_id
   where claimed.finish_deadline >= p_now - interval '24 hours'
$$;

-- ---------------------------------------------------------------------------
-- ping_timer_dispatch() — pg_cron's job. Returns the pg_net request id, or
-- null when no finish-timer needs claiming or the Vault secrets aren't set (so
-- the local stack and CI never send). Stale rows count as due, so the backend
-- claims (and silences) them once instead of them waiting forever. The request
-- runs after this transaction commits; 60s covers a Render cold start.
-- ---------------------------------------------------------------------------
create or replace function chore.ping_timer_dispatch(p_now timestamptz default now())
returns bigint
language plpgsql set search_path = '' as $$
declare
  backend_url text;
  secret      text;
begin
  if not exists (
    select 1 from chore.chore_instances
     where state = 'IN_PROGRESS'
       and finish_deadline < p_now
       and finish_notified_at is null
  ) then
    return null;
  end if;

  select decrypted_secret into backend_url
    from vault.decrypted_secrets where name = 'chore_backend_url';
  select decrypted_secret into secret
    from vault.decrypted_secrets where name = 'chore_reminder_secret';
  if backend_url is null or secret is null then
    return null;
  end if;

  return net.http_post(
    url                  := rtrim(backend_url, '/') || '/timers/dispatch',
    headers              := jsonb_build_object(
                              'Content-Type', 'application/json',
                              'x-reminder-secret', secret),
    timeout_milliseconds := 60000
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants. 0002's default privileges give every new function to the API roles,
-- so take them back. Only the scheduler (postgres) sweeps and pings; only the
-- backend (service role) claims.
-- ---------------------------------------------------------------------------
revoke execute on function chore.sweep_timers(timestamptz)
  from public, anon, authenticated, service_role;
revoke execute on function chore.ping_timer_dispatch(timestamptz)
  from public, anon, authenticated, service_role;
revoke execute on function chore.claim_overdue_finish_timers(timestamptz)
  from public, anon, authenticated;
grant execute on function chore.claim_overdue_finish_timers(timestamptz) to service_role;

-- ---------------------------------------------------------------------------
-- The schedules. cron.schedule() with an existing name updates that job, so
-- rerunning this file is safe. pg_cron and pg_net are created by 0024 and 0026.
-- ---------------------------------------------------------------------------
select cron.schedule(
  'chore-timer-sweep',
  '* * * * *',
  $$select chore.sweep_timers()$$
);

select cron.schedule(
  'chore-timer-dispatch',
  '* * * * *',
  $$select chore.ping_timer_dispatch()$$
);
