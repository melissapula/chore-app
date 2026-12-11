-- Timer sweep in pg_cron (0030): sweep_timers() releases lapsed claims and marks
-- overdue required chores MISSED; claim_overdue_finish_timers() stamps expired
-- finish-timers once and returns only those under 24 hours old;
-- ping_timer_dispatch() asks the backend to push; grants; both schedules.
-- Every run passes a fixed p_now of 2026-11-04 12:00 UTC.
begin;
\ir helpers/setup.psql

select plan(35);
select tests.seed();

-- Fixtures, as postgres, all in house A except fin_b:
--   claim_lapsed  CLAIMED by kid_a1, start deadline 11:00     -> released
--   claim_live    CLAIMED by kid_a2, start deadline 13:00     -> untouched
--   req_overdue   ASSIGNED to kid_a1, due 11:00               -> MISSED
--   req_future    ASSIGNED to kid_a2, due 23:00               -> untouched
--   req_submitted SUBMITTED by kid_a1, due 11:00              -> untouched
--   fin_overdue   IN_PROGRESS, finish deadline 11:30          -> claimed, pushed
--   fin_live      IN_PROGRESS, finish deadline 12:30          -> untouched
--   fin_stale     IN_PROGRESS, finish deadline 2 days ago     -> stamped, not pushed
--   fin_recent    IN_PROGRESS, finish deadline 23h59m ago     -> pushed
--   fin_b         IN_PROGRESS in house B, deadline 11:00      -> pushed, household B
insert into chore.chores
  (id, household_id, title, chore_type, value_cents, assigned_kid_id, due_type)
values
  (tests.id_of('paid_a'), tests.id_of('house_a'), 'Vacuum', 'paid', 100, null, null),
  (tests.id_of('stale_a'), tests.id_of('house_a'), 'Old chore', 'paid', 100, null, null),
  (tests.id_of('recent_a'), tests.id_of('house_a'), 'Almost a day', 'paid', 100, null, null),
  (tests.id_of('req_a'), tests.id_of('house_a'), 'Make bed', 'required', 0,
   tests.id_of('kid_a1'), 'end_of_day'),
  (tests.id_of('paid_b'), tests.id_of('house_b'), 'Sweep', 'paid', 50, null, null);

insert into chore.chore_instances
  (id, household_id, chore_id, state, claimed_by, claimed_at, start_deadline,
   started_at, finish_deadline, assigned_to, due_date)
values
  (tests.id_of('claim_lapsed'), tests.id_of('house_a'), tests.id_of('paid_a'), 'CLAIMED',
   tests.id_of('kid_a1'), '2026-11-04 10:00:00+00', '2026-11-04 11:00:00+00', null, null, null, null),
  (tests.id_of('claim_live'), tests.id_of('house_a'), tests.id_of('paid_a'), 'CLAIMED',
   tests.id_of('kid_a2'), '2026-11-04 11:30:00+00', '2026-11-04 13:00:00+00', null, null, null, null),
  (tests.id_of('req_overdue'), tests.id_of('house_a'), tests.id_of('req_a'), 'ASSIGNED',
   null, null, null, null, null, tests.id_of('kid_a1'), '2026-11-04 11:00:00+00'),
  (tests.id_of('req_future'), tests.id_of('house_a'), tests.id_of('req_a'), 'ASSIGNED',
   null, null, null, null, null, tests.id_of('kid_a2'), '2026-11-04 23:00:00+00'),
  (tests.id_of('req_submitted'), tests.id_of('house_a'), tests.id_of('req_a'), 'SUBMITTED',
   null, null, null, null, null, tests.id_of('kid_a1'), '2026-11-04 11:00:00+00'),
  (tests.id_of('fin_overdue'), tests.id_of('house_a'), tests.id_of('paid_a'), 'IN_PROGRESS',
   tests.id_of('kid_a1'), '2026-11-04 10:00:00+00', null,
   '2026-11-04 10:30:00+00', '2026-11-04 11:30:00+00', null, null),
  (tests.id_of('fin_live'), tests.id_of('house_a'), tests.id_of('paid_a'), 'IN_PROGRESS',
   tests.id_of('kid_a2'), '2026-11-04 11:00:00+00', null,
   '2026-11-04 11:30:00+00', '2026-11-04 12:30:00+00', null, null),
  (tests.id_of('fin_stale'), tests.id_of('house_a'), tests.id_of('stale_a'), 'IN_PROGRESS',
   tests.id_of('kid_a1'), '2026-11-02 10:00:00+00', null,
   '2026-11-02 10:30:00+00', '2026-11-02 12:00:00+00', null, null),
  (tests.id_of('fin_recent'), tests.id_of('house_a'), tests.id_of('recent_a'), 'IN_PROGRESS',
   tests.id_of('kid_a2'), '2026-11-03 10:00:00+00', null,
   '2026-11-03 10:30:00+00', '2026-11-03 12:01:00+00', null, null),
  (tests.id_of('fin_b'), tests.id_of('house_b'), tests.id_of('paid_b'), 'IN_PROGRESS',
   tests.id_of('kid_b1'), '2026-11-04 10:00:00+00', null,
   '2026-11-04 10:30:00+00', '2026-11-04 11:00:00+00', null, null);

-- sweep_timers() -------------------------------------------------------------------
select results_eq(
  $$ select released, missed from chore.sweep_timers('2026-11-04 12:00:00+00') $$,
  $$ values (1, 1) $$,
  'sweep: one claim released and one required chore missed');

select results_eq(
  $$ select state::text, claimed_by, claimed_at, start_deadline
       from chore.chore_instances where id = tests.id_of('claim_lapsed') $$,
  $$ values ('OPEN'::text, null::uuid, null::timestamptz, null::timestamptz) $$,
  'sweep: a lapsed claim goes back to OPEN with the claimer cleared');
select results_eq(
  $$ select state::text, claimed_by, start_deadline
       from chore.chore_instances where id = tests.id_of('claim_live') $$,
  $$ values ('CLAIMED'::text, tests.id_of('kid_a2'), '2026-11-04 13:00:00+00'::timestamptz) $$,
  'sweep: a claim with time left is untouched');

select is(
  (select state::text from chore.chore_instances where id = tests.id_of('req_overdue')),
  'MISSED', 'sweep: an ASSIGNED chore past its due date is MISSED');
select is(
  (select state::text from chore.chore_instances where id = tests.id_of('req_future')),
  'ASSIGNED', 'sweep: an ASSIGNED chore not yet due stays ASSIGNED');
select is(
  (select state::text from chore.chore_instances where id = tests.id_of('req_submitted')),
  'SUBMITTED', 'sweep: a SUBMITTED chore past its due date stays SUBMITTED');

select results_eq(
  $$ select state::text, finish_notified_at
       from chore.chore_instances where id = tests.id_of('fin_overdue') $$,
  $$ values ('IN_PROGRESS'::text, null::timestamptz) $$,
  'sweep: an expired finish-timer is left for the parent and not stamped');

select results_eq(
  $$ select released, missed from chore.sweep_timers('2026-11-04 12:00:00+00') $$,
  $$ values (0, 0) $$,
  'sweep: a second run changes nothing');

-- ping_timer_dispatch(), before the claim while rows are due -------------------------
select is(chore.ping_timer_dispatch('2026-11-04 12:00:00+00'), null,
  'ping: no Vault secrets means no request, even when due');
select is_empty($$ select 1 from net.http_request_queue $$,
  'ping: nothing was queued without secrets');

select vault.create_secret('https://backend.test/', 'chore_backend_url');
select vault.create_secret('s3cret', 'chore_reminder_secret');

select is(chore.ping_timer_dispatch('2026-11-01 00:00:00+00'), null,
  'ping: nothing is overdue, so no request');
select isnt(chore.ping_timer_dispatch('2026-11-04 12:00:00+00'), null,
  'ping: an expired finish-timer queues a request');
select results_eq(
  $$ select method::text, url, headers ->> 'x-reminder-secret', timeout_milliseconds
       from net.http_request_queue $$,
  $$ values ('POST'::text, 'https://backend.test/timers/dispatch'::text, 's3cret'::text, 60000) $$,
  'ping: one POST to the timer dispatch endpoint with the secret header and a 60s timeout');
select is(
  (select finish_notified_at from chore.chore_instances where id = tests.id_of('fin_overdue')),
  null, 'ping: the ping itself stamps nothing');

-- claim_overdue_finish_timers() -----------------------------------------------------
select set_eq(
  $$ select instance_id, household_id, title
       from chore.claim_overdue_finish_timers('2026-11-04 12:00:00+00') $$,
  $$ values (tests.id_of('fin_overdue'), tests.id_of('house_a'), 'Vacuum'::text),
            (tests.id_of('fin_recent'), tests.id_of('house_a'), 'Almost a day'::text),
            (tests.id_of('fin_b'), tests.id_of('house_b'), 'Sweep'::text) $$,
  'claim: each expired finish-timer under 24 hours old, with its household and title');

select is(
  (select finish_notified_at from chore.chore_instances where id = tests.id_of('fin_overdue')),
  '2026-11-04 12:00:00+00'::timestamptz, 'claim: a claimed row is stamped with p_now');
select is(
  (select finish_notified_at from chore.chore_instances where id = tests.id_of('fin_stale')),
  '2026-11-04 12:00:00+00'::timestamptz,
  'claim: a finish-timer over 24 hours old is stamped though not returned');
select is(
  (select finish_notified_at from chore.chore_instances where id = tests.id_of('fin_live')),
  null, 'claim: a finish-timer with time left is not stamped');
select is(
  (select state::text from chore.chore_instances where id = tests.id_of('fin_overdue')),
  'IN_PROGRESS', 'claim: the state is left for the parent to decide');

select is_empty(
  $$ select 1 from chore.claim_overdue_finish_timers('2026-11-04 12:01:00+00') $$,
  'claim: a second call returns nothing');
select is(chore.ping_timer_dispatch('2026-11-04 12:01:00+00'), null,
  'ping: once everything is stamped, no request');

-- An extended timer (parent reset finish_notified_at, 0013) is claimed again.
update chore.chore_instances
   set finish_deadline = '2026-11-04 12:10:00+00', finish_notified_at = null
 where id = tests.id_of('fin_overdue');
select results_eq(
  $$ select instance_id from chore.claim_overdue_finish_timers('2026-11-04 12:15:00+00') $$,
  $$ values (tests.id_of('fin_overdue')) $$,
  'claim: an extended timer that runs out again is claimed again');

-- Grants ---------------------------------------------------------------------------
select is(
  has_function_privilege('anon', 'chore.sweep_timers(timestamptz)', 'execute'),
  false, 'grant: anon cannot call sweep_timers');
select is(
  has_function_privilege('authenticated', 'chore.sweep_timers(timestamptz)', 'execute'),
  false, 'grant: authenticated cannot call sweep_timers');
select is(
  has_function_privilege('service_role', 'chore.sweep_timers(timestamptz)', 'execute'),
  false, 'grant: the service role cannot call sweep_timers');
select is(
  has_function_privilege('service_role', 'chore.claim_overdue_finish_timers(timestamptz)', 'execute'),
  true, 'grant: the service role can call claim_overdue_finish_timers');
select is(
  has_function_privilege('anon', 'chore.claim_overdue_finish_timers(timestamptz)', 'execute'),
  false, 'grant: anon cannot call claim_overdue_finish_timers');
select is(
  has_function_privilege('authenticated', 'chore.claim_overdue_finish_timers(timestamptz)', 'execute'),
  false, 'grant: authenticated cannot call claim_overdue_finish_timers');
select is(
  has_function_privilege('anon', 'chore.ping_timer_dispatch(timestamptz)', 'execute'),
  false, 'grant: anon cannot call ping_timer_dispatch');
select is(
  has_function_privilege('authenticated', 'chore.ping_timer_dispatch(timestamptz)', 'execute'),
  false, 'grant: authenticated cannot call ping_timer_dispatch');
select is(
  has_function_privilege('service_role', 'chore.ping_timer_dispatch(timestamptz)', 'execute'),
  false, 'grant: the service role cannot call ping_timer_dispatch');

-- A signed-in parent calling through the API is refused, not just hidden.
select tests.act_as(tests.id_of('parent_a'));
select throws_ok(
  $$ select chore.sweep_timers() $$,
  '42501', null, 'grant: a parent cannot run the sweep');
select throws_ok(
  $$ select * from chore.claim_overdue_finish_timers() $$,
  '42501', null, 'grant: a parent cannot claim finish-timers');
select tests.reset_actor();

-- The schedules --------------------------------------------------------------------
select results_eq(
  $$ select schedule, command from cron.job where jobname = 'chore-timer-sweep' $$,
  $$ values ('* * * * *'::text, 'select chore.sweep_timers()'::text) $$,
  'cron: the state sweep runs every minute');
select results_eq(
  $$ select schedule, command from cron.job where jobname = 'chore-timer-dispatch' $$,
  $$ values ('* * * * *'::text, 'select chore.ping_timer_dispatch()'::text) $$,
  'cron: the dispatch ping runs every minute');

select * from finish();
rollback;
