-- ============================================================================
-- Chore App — 0026 parent-set chore reminders
--
-- A parent picks kids, weekdays (0 = Sunday, as in 0024), a local time and an
-- optional message. At that time each chosen kid who still has something open
-- gets one web push listing it. "Open" for a kid: a required instance ASSIGNED
-- to them, or a paid one they hold in CLAIMED (start timer not lapsed, 0021) or
-- IN_PROGRESS. A kid with nothing open gets nothing.
--
-- Why the database starts it: the push must be signed with the VAPID private
-- key, which only the backend holds, and the backend sleeps (Render free tier).
-- So pg_cron runs ping_reminder_dispatch() every minute. It is a cheap check
-- that does nothing unless a reminder is due. When one is, it POSTs (pg_net) to
-- the backend's /reminders/dispatch with a shared secret. That request wakes
-- the backend, which calls claim_due_reminders() and sends the pushes.
--
-- The window: a reminder goes out from its time to 30 minutes after it, then is
-- skipped for that day. remind_at is limited to 05:00-22:00, so the window never
-- crosses local midnight and "which day is it for" stays unambiguous.
--
-- At most once per reminder per day: claim_due_reminders() stamps last_run_on
-- with the local date in the same UPDATE that picks the due rows. Two
-- overlapping dispatches serialize on the row lock, and the second finds the
-- stamp and skips the row. Editing the time or weekdays clears the stamp, so
-- the new schedule can run the same day.
--
-- The backend URL and the secret live in Vault (chore_backend_url,
-- chore_reminder_secret), set once by hand in prod (DEPLOY.md). Without them the
-- ping does nothing, so the local stack and CI never send anything.
--
-- Turning on pg_net is project-wide; the job is namespaced like 0024's.
-- ============================================================================

set search_path = chore, public;

-- ---------------------------------------------------------------------------
-- reminders
-- ---------------------------------------------------------------------------
create table chore.reminders (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references chore.households (id) on delete cascade,
  created_by   uuid references chore.users (id) on delete set null,
  -- 1-7 weekdays, 0-6, no nulls. An array with a null is never contained by a
  -- null-free one, so <@ also rejects nulls.
  days         int[] not null
    constraint reminders_days check (
      cardinality(days) between 1 and 7
      and days <@ array[0, 1, 2, 3, 4, 5, 6]),
  remind_at    time not null
    constraint reminders_remind_at check (remind_at between '05:00' and '22:00'),
  -- null when there is no message; the push then uses a default line.
  message      text
    constraint reminders_message check (char_length(message) between 1 and 120),
  active       boolean not null default true,
  -- the local date this reminder was last handled (sent or found nothing open).
  last_run_on  date,
  created_at   timestamptz not null default now()
);
create index reminders_household_idx on chore.reminders (household_id);

-- Changing a reminder's time or weekdays makes it a new schedule, so forget
-- that it already ran today. Without this, moving a 07:00 reminder that has run
-- to 19:00 the same day would skip tonight. Days compare as sets, so a reorder
-- alone doesn't count. Pausing or editing only the message keeps the stamp.
create or replace function chore.reminders_reset_last_run()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.remind_at is distinct from old.remind_at
     or not (new.days <@ old.days and old.days <@ new.days) then
    new.last_run_on := null;
  end if;
  return new;
end;
$$;

create trigger reminders_reset_last_run
  before update of remind_at, days on chore.reminders
  for each row execute function chore.reminders_reset_last_run();

revoke execute on function chore.reminders_reset_last_run() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- reminder_kids — which kids a reminder is for.
-- ---------------------------------------------------------------------------
create table chore.reminder_kids (
  reminder_id uuid not null references chore.reminders (id) on delete cascade,
  kid_id      uuid not null references chore.users (id) on delete cascade,
  primary key (reminder_id, kid_id)
);
create index reminder_kids_kid_idx on chore.reminder_kids (kid_id);

-- A reminder's kids must be kids of the reminder's household. RLS can't say
-- this cleanly (users.role), so a trigger does. SECURITY DEFINER so the answer
-- doesn't depend on what the caller can see.
create or replace function chore.reminder_kids_check_kid()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not exists (
    select 1
      from chore.reminders r
      join chore.users u on u.household_id = r.household_id
     where r.id = new.reminder_id
       and u.id = new.kid_id
       and u.role = 'kid'
  ) then
    raise exception 'a reminder can only include kids of its own household'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger reminder_kids_check_kid
  before insert or update on chore.reminder_kids
  for each row execute function chore.reminder_kids_check_kid();

revoke execute on function chore.reminder_kids_check_kid() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- RLS: parents of the household do everything; kids get nothing.
-- ---------------------------------------------------------------------------
alter table chore.reminders     enable row level security;
alter table chore.reminder_kids enable row level security;

create policy reminders_parent_all on chore.reminders
  for all using (household_id = chore.app_household_id() and chore.app_is_parent())
  with check (household_id = chore.app_household_id() and chore.app_is_parent());

-- The subquery reads reminders under the caller's own RLS, so it only finds
-- reminders of the caller's household.
create policy reminder_kids_parent_all on chore.reminder_kids
  for all using (
    chore.app_is_parent()
    and exists (select 1 from chore.reminders r where r.id = reminder_id))
  with check (
    chore.app_is_parent()
    and exists (select 1 from chore.reminders r where r.id = reminder_id));

grant all on chore.reminders, chore.reminder_kids to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- reminder_in_window() — the one definition of "due now", shared by
-- reminders_due() and claim_due_reminders(). Not yet handled today, today is
-- one of its days, and the local time is 0-30 minutes past remind_at.
-- ---------------------------------------------------------------------------
create or replace function chore.reminder_in_window(
  p_days        int[],
  p_remind_at   time,
  p_last_run_on date,
  p_timezone    text,
  p_now         timestamptz
) returns boolean
language sql stable set search_path = '' as $$
  select p_last_run_on is distinct from (p_now at time zone p_timezone)::date
     and extract(dow from (p_now at time zone p_timezone))::int = any (p_days)
     and (p_now at time zone p_timezone)::time
         between p_remind_at and p_remind_at + interval '30 minutes'
$$;

-- ---------------------------------------------------------------------------
-- reminders_due() — is any active reminder due now? pg_cron's cheap check.
-- ---------------------------------------------------------------------------
create or replace function chore.reminders_due(p_now timestamptz default now())
returns boolean
language sql stable set search_path = '' as $$
  select exists (
    select 1
      from chore.reminders r
      join chore.households h on h.id = r.household_id
     where r.active
       and chore.reminder_in_window(r.days, r.remind_at, r.last_run_on, h.timezone, p_now)
  )
$$;

-- ---------------------------------------------------------------------------
-- claim_due_reminders() — stamp every due reminder and return one row per kid
-- with something open: the reminder's message and the open chores' titles,
-- soonest due first. p_now exists for the tests; the backend passes nothing.
-- ---------------------------------------------------------------------------
create or replace function chore.claim_due_reminders(p_now timestamptz default now())
returns table (kid_id uuid, message text, open_titles text[])
language sql volatile set search_path = '' as $$
  with due as (
    update chore.reminders r
       set last_run_on = (p_now at time zone h.timezone)::date
      from chore.households h
     where h.id = r.household_id
       and r.active
       and chore.reminder_in_window(r.days, r.remind_at, r.last_run_on, h.timezone, p_now)
    returning r.id, r.message
  )
  select k.kid_id, due.message, o.titles
    from due
    join chore.reminder_kids k on k.reminder_id = due.id
   cross join lateral (
     select array_agg(c.title order by i.due_date nulls last, c.title) as titles
       from chore.chore_instances i
       join chore.chores c on c.id = i.chore_id
      where (i.state = 'ASSIGNED' and i.assigned_to = k.kid_id)
         or (i.state = 'IN_PROGRESS' and i.claimed_by = k.kid_id)
         or (i.state = 'CLAIMED' and i.claimed_by = k.kid_id
             and coalesce(i.start_deadline > p_now, true))
   ) o
   where o.titles is not null
$$;

-- ---------------------------------------------------------------------------
-- kid_push_status() — for the parent's "no notifications" warning. Parents
-- can't read their kids' push_subscriptions under RLS, so this answers only
-- the yes/no, for the caller's own household.
-- ---------------------------------------------------------------------------
create or replace function chore.kid_push_status()
returns table (kid_id uuid, has_push boolean)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not chore.app_is_parent() then
    raise exception 'only a parent can read push status';
  end if;

  return query
    select u.id,
           exists (select 1 from chore.push_subscriptions s where s.user_id = u.id)
      from chore.users u
     where u.household_id = chore.app_household_id()
       and u.role = 'kid';
end;
$$;

-- ---------------------------------------------------------------------------
-- ping_reminder_dispatch() — pg_cron's job. Returns the pg_net request id, or
-- null when nothing is due or the Vault secrets aren't set. The request runs
-- after this transaction commits; 60s covers a Render cold start.
-- ---------------------------------------------------------------------------
create extension if not exists pg_net with schema extensions;

create or replace function chore.ping_reminder_dispatch(p_now timestamptz default now())
returns bigint
language plpgsql set search_path = '' as $$
declare
  backend_url text;
  secret      text;
begin
  if not chore.reminders_due(p_now) then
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
    url                  := rtrim(backend_url, '/') || '/reminders/dispatch',
    headers              := jsonb_build_object(
                              'Content-Type', 'application/json',
                              'x-reminder-secret', secret),
    timeout_milliseconds := 60000
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants. 0002's default privileges give every new function to the API roles,
-- so take them back. Only the backend (service role) claims; only the
-- scheduler (postgres) pings; parents call kid_push_status. The service role
-- keeps reminder_in_window because claim_due_reminders calls it as the caller.
-- ---------------------------------------------------------------------------
revoke execute on function chore.reminder_in_window(int[], time, date, text, timestamptz)
  from public, anon, authenticated;
revoke execute on function chore.reminders_due(timestamptz)
  from public, anon, authenticated, service_role;
revoke execute on function chore.ping_reminder_dispatch(timestamptz)
  from public, anon, authenticated, service_role;
revoke execute on function chore.claim_due_reminders(timestamptz)
  from public, anon, authenticated;
grant execute on function chore.claim_due_reminders(timestamptz) to service_role;
revoke execute on function chore.kid_push_status() from public, anon;
grant execute on function chore.kid_push_status() to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- The schedule. cron.schedule() with an existing name updates that job.
-- ---------------------------------------------------------------------------
select cron.schedule(
  'chore-reminder-dispatch',
  '* * * * *',
  $$select chore.ping_reminder_dispatch()$$
);
