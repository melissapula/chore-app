-- Chore reminders (0026): the reminders + reminder_kids tables and their RLS, the
-- kid-household trigger, the 30-minute window, claim_due_reminders() and its
-- only-when-open rule, kid_push_status(), ping_reminder_dispatch() and its
-- schedule. Every run passes a fixed p_now: 2026-11-02 is a Monday, and Chicago
-- is UTC-6 that week, so 15:00 UTC is 09:00 there.
begin;
\ir helpers/setup.psql

select plan(72);
select tests.seed();

-- Fixtures, as postgres. House A (America/Chicago):
--   rem_a      Mon + Wed 09:00, "Bedtime chores!", kid_a1 + kid_a2
--   rem_paused every day 09:00, paused, kid_a1
-- House B (Asia/Tokyo, 15 hours ahead):
--   rem_b      Tue 06:00, no message, kid_b1  (Tue 06:00 Tokyo = Mon 21:00 UTC)
-- Open chores: kid_a1 holds a required ASSIGNED "Make bed" and the seed's paid
-- "Rake leaves", CLAIMED with time left. kid_a2 holds nothing open: a lapsed
-- claim and a SUBMITTED chore. kid_b1 has an ASSIGNED "Sweep".
update chore.households set timezone = 'Asia/Tokyo' where id = tests.id_of('house_b');

insert into chore.chores
  (id, household_id, title, chore_type, value_cents, assigned_kid_id, due_type)
values
  (tests.id_of('req_a'), tests.id_of('house_a'), 'Make bed', 'required', 0,
   tests.id_of('kid_a1'), 'end_of_day'),
  (tests.id_of('lapsed_a'), tests.id_of('house_a'), 'Vacuum', 'paid', 100, null, null),
  (tests.id_of('subm_a'), tests.id_of('house_a'), 'Dishes', 'paid', 100, null, null),
  (tests.id_of('req_b'), tests.id_of('house_b'), 'Sweep', 'required', 0,
   tests.id_of('kid_b1'), 'end_of_day');

insert into chore.chore_instances
  (household_id, chore_id, state, assigned_to, claimed_by, start_deadline, due_date)
values
  (tests.id_of('house_a'), tests.id_of('req_a'), 'ASSIGNED', tests.id_of('kid_a1'), null, null,
   '2026-11-02 23:59:59 America/Chicago'),
  (tests.id_of('house_a'), tests.id_of('lapsed_a'), 'CLAIMED', null, tests.id_of('kid_a2'),
   '2026-11-01 12:00:00+00', null),
  (tests.id_of('house_a'), tests.id_of('subm_a'), 'SUBMITTED', null, tests.id_of('kid_a2'), null, null),
  (tests.id_of('house_b'), tests.id_of('req_b'), 'ASSIGNED', tests.id_of('kid_b1'), null, null, null);

update chore.chore_instances
   set state = 'CLAIMED', claimed_by = tests.id_of('kid_a1'),
       start_deadline = '2026-11-30 12:00:00+00'
 where id = tests.id_of('inst_a');

insert into chore.reminders (id, household_id, created_by, days, remind_at, message, active)
values
  (tests.id_of('rem_a'), tests.id_of('house_a'), tests.id_of('parent_a'), '{1,3}', '09:00',
   'Bedtime chores!', true),
  (tests.id_of('rem_paused'), tests.id_of('house_a'), tests.id_of('parent_a'), '{0,1,2,3,4,5,6}',
   '09:00', null, false),
  (tests.id_of('rem_b'), tests.id_of('house_b'), tests.id_of('parent_b'), '{2}', '06:00', null, true);

insert into chore.reminder_kids (reminder_id, kid_id)
values (tests.id_of('rem_a'), tests.id_of('kid_a1')),
       (tests.id_of('rem_a'), tests.id_of('kid_a2')),
       (tests.id_of('rem_paused'), tests.id_of('kid_a1')),
       (tests.id_of('rem_b'), tests.id_of('kid_b1'));

-- Table checks -------------------------------------------------------------------
select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at)
     values (tests.id_of('house_a'), '{1}', '04:59') $$,
  '23514', null, 'check: remind_at before 05:00 is rejected');
select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at)
     values (tests.id_of('house_a'), '{1}', '22:01') $$,
  '23514', null, 'check: remind_at after 22:00 is rejected');
select lives_ok(
  $$ insert into chore.reminders (household_id, days, remind_at)
     values (tests.id_of('house_a'), '{1}', '05:00'), (tests.id_of('house_a'), '{1}', '22:00') $$,
  'check: 05:00 and 22:00 are accepted');
select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at)
     values (tests.id_of('house_a'), '{}', '09:00') $$,
  '23514', null, 'check: a reminder needs at least one day');
select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at)
     values (tests.id_of('house_a'), '{7}', '09:00') $$,
  '23514', null, 'check: day 7 is out of range');
select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at)
     values (tests.id_of('house_a'), '{1,null}', '09:00') $$,
  '23514', null, 'check: a null day is rejected');
select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at, message)
     values (tests.id_of('house_a'), '{1}', '09:00', repeat('x', 121)) $$,
  '23514', null, 'check: a message over 120 characters is rejected');
select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at, message)
     values (tests.id_of('house_a'), '{1}', '09:00', '') $$,
  '23514', null, 'check: an empty message is rejected (use null)');

-- Kid-household trigger ----------------------------------------------------------
select throws_ok(
  $$ insert into chore.reminder_kids (reminder_id, kid_id)
     values (tests.id_of('rem_a'), tests.id_of('kid_b1')) $$,
  '23514', null, 'trigger: a kid from another household is rejected');
select throws_ok(
  $$ insert into chore.reminder_kids (reminder_id, kid_id)
     values (tests.id_of('rem_a'), tests.id_of('parent_a')) $$,
  '23514', null, 'trigger: a parent cannot be a reminder''s kid');
select throws_ok(
  $$ update chore.reminder_kids set kid_id = tests.id_of('kid_b2')
      where reminder_id = tests.id_of('rem_a') and kid_id = tests.id_of('kid_a2') $$,
  '23514', null, 'trigger: an update to another household''s kid is rejected');

-- The window (reminders_due has no side effects) ---------------------------------
select is(chore.reminders_due('2026-11-02 14:59:00+00'), false,
  'window: one minute early is not due');
select is(chore.reminders_due('2026-11-02 15:00:00+00'), true,
  'window: on time (0 minutes late) is due');
select is(chore.reminders_due('2026-11-02 15:29:00+00'), true,
  'window: 29 minutes late is due');
select is(chore.reminders_due('2026-11-02 15:30:00+00'), true,
  'window: 30 minutes late is still due');
select is(chore.reminders_due('2026-11-02 15:31:00+00'), false,
  'window: 31 minutes late is skipped');
select is(chore.reminders_due('2026-11-03 15:00:00+00'), false,
  'weekday: Tuesday 09:00 in Chicago is not a rem_a day');
select is(chore.reminders_due('2026-11-02 21:00:00+00'), true,
  'timezone: Monday 21:00 UTC is Tuesday 06:00 in Tokyo, so rem_b is due');

-- Claiming ---------------------------------------------------------------------
select is_empty(
  $$ select 1 from chore.claim_due_reminders('2026-11-02 15:31:00+00') $$,
  'claim: nothing is claimed outside the window');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_a')), null,
  'claim: a skipped reminder is not stamped');

select results_eq(
  $$ select kid_id, message, open_titles from chore.claim_due_reminders('2026-11-02 15:10:00+00') $$,
  $$ values (tests.id_of('kid_a1'), 'Bedtime chores!'::text, array['Make bed', 'Rake leaves']) $$,
  'claim: only kid_a1 has open chores; kid_a2''s lapsed and submitted ones don''t count');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_a')),
  '2026-11-02'::date,
  'claim: the reminder is stamped with its local date');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_paused')), null,
  'claim: a paused reminder is never claimed');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_b')), null,
  'claim: another household''s reminder outside its window is untouched');

select is_empty(
  $$ select 1 from chore.claim_due_reminders('2026-11-02 15:20:00+00') $$,
  'claim: a second claim the same day returns nothing');
select is(chore.reminders_due('2026-11-02 15:20:00+00'), false,
  'claim: once handled, the reminder is no longer due today');

select results_eq(
  $$ select kid_id, message, open_titles from chore.claim_due_reminders('2026-11-02 21:00:00+00') $$,
  $$ values (tests.id_of('kid_b1'), null::text, array['Sweep']) $$,
  'claim: Tokyo''s reminder goes out on its local Tuesday');

-- Wednesday: a new local day. kid_a1 is done with everything; kid_a2 has a new chore.
update chore.chore_instances set state = 'CONFIRMED'
 where chore_id = tests.id_of('req_a');
update chore.chore_instances set state = 'SUBMITTED'
 where id = tests.id_of('inst_a');
insert into chore.chore_instances (household_id, chore_id, state, assigned_to)
values (tests.id_of('house_a'), tests.id_of('req_a'), 'ASSIGNED', tests.id_of('kid_a2'));

-- Dispatch ping (before Wednesday's claim, while rem_a is due) ---------------------
select is(chore.ping_reminder_dispatch('2026-11-04 15:00:00+00'), null,
  'ping: no Vault secrets means no request, even when due');
select is_empty($$ select 1 from net.http_request_queue $$,
  'ping: nothing was queued without secrets');

select vault.create_secret('https://backend.test/', 'chore_backend_url');
select vault.create_secret('s3cret', 'chore_reminder_secret');

select is(chore.ping_reminder_dispatch('2026-11-04 16:00:00+00'), null,
  'ping: nothing is due, so no request');
select isnt(chore.ping_reminder_dispatch('2026-11-04 15:00:00+00'), null,
  'ping: a due reminder queues a request');
select results_eq(
  $$ select method::text, url, headers ->> 'x-reminder-secret', timeout_milliseconds
       from net.http_request_queue $$,
  $$ values ('POST'::text, 'https://backend.test/reminders/dispatch'::text, 's3cret'::text, 60000) $$,
  'ping: one POST to the dispatch endpoint with the secret header and a 60s timeout');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_a')),
  '2026-11-02'::date,
  'ping: the ping itself claims nothing');

select results_eq(
  $$ select kid_id, message, open_titles from chore.claim_due_reminders('2026-11-04 15:05:00+00') $$,
  $$ values (tests.id_of('kid_a2'), 'Bedtime chores!'::text, array['Make bed']) $$,
  'claim: Wednesday is a new day; only the kid with something open is reminded');

-- Editing after it ran (rem_a is stamped 2026-11-04) -----------------------------
update chore.reminders set message = 'Chores!' where id = tests.id_of('rem_a');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_a')),
  '2026-11-04'::date,
  'edit: changing only the message keeps today''s stamp');
update chore.reminders set active = false where id = tests.id_of('rem_a');
update chore.reminders set active = true where id = tests.id_of('rem_a');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_a')),
  '2026-11-04'::date,
  'edit: pausing and resuming keeps today''s stamp');
update chore.reminders set days = '{3,1}', remind_at = '09:00' where id = tests.id_of('rem_a');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_a')),
  '2026-11-04'::date,
  'edit: resaving the same days in another order and the same time keeps the stamp');

update chore.reminders set remind_at = '10:00' where id = tests.id_of('rem_a');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_a')), null,
  'edit: moving the time clears the stamp');
select results_eq(
  $$ select kid_id, message, open_titles from chore.claim_due_reminders('2026-11-04 16:05:00+00') $$,
  $$ values (tests.id_of('kid_a2'), 'Chores!'::text, array['Make bed']) $$,
  'edit: a reminder moved later the same day runs again at its new time');

update chore.reminders set days = '{1,3,5}' where id = tests.id_of('rem_a');
select is(
  (select last_run_on from chore.reminders where id = tests.id_of('rem_a')), null,
  'edit: changing the weekdays clears the stamp');

-- RLS: parents ---------------------------------------------------------------------
select tests.act_as(tests.id_of('parent_a'));

select ok(
  exists (select 1 from chore.reminders where id = tests.id_of('rem_a')),
  'rls: a parent sees their household''s reminders');
select is(
  (select count(*)::int from chore.reminders where household_id = tests.id_of('house_b')), 0,
  'rls: a parent sees no other household''s reminders');
select is(
  (select count(*)::int from chore.reminder_kids where reminder_id = tests.id_of('rem_a')), 2,
  'rls: a parent sees their reminders'' kids');
select is(
  (select count(*)::int from chore.reminder_kids where reminder_id = tests.id_of('rem_b')), 0,
  'rls: a parent sees no other household''s reminder kids');

select lives_ok(
  $$ insert into chore.reminders (id, household_id, created_by, days, remind_at)
     values (tests.id_of('rem_new'), tests.id_of('house_a'), tests.id_of('parent_a'), '{5}', '17:00') $$,
  'rls: a parent can create a reminder');
select lives_ok(
  $$ insert into chore.reminder_kids (reminder_id, kid_id)
     values (tests.id_of('rem_new'), tests.id_of('kid_a2')) $$,
  'rls: a parent can add their kid to it');
select is(
  tests.affected_rows($$ update chore.reminders set active = false
                          where id = tests.id_of('rem_new') $$), 1,
  'rls: a parent can pause their reminder');
select is(
  tests.affected_rows($$ delete from chore.reminder_kids
                          where reminder_id = tests.id_of('rem_new') $$), 1,
  'rls: a parent can remove a kid from their reminder');
select is(
  tests.affected_rows($$ delete from chore.reminders where id = tests.id_of('rem_new') $$), 1,
  'rls: a parent can delete their reminder');

select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at)
     values (tests.id_of('house_b'), '{1}', '09:00') $$,
  '42501', null, 'rls: a parent cannot create a reminder in another household');
select throws_ok(
  $$ insert into chore.reminder_kids (reminder_id, kid_id)
     values (tests.id_of('rem_b'), tests.id_of('kid_b2')) $$,
  '42501', null, 'rls: a parent cannot add a kid to another household''s reminder');
select is(
  tests.affected_rows($$ update chore.reminders set message = 'hacked'
                          where id = tests.id_of('rem_b') $$), 0,
  'rls: a parent cannot update another household''s reminder');
select is(
  tests.affected_rows($$ delete from chore.reminders where id = tests.id_of('rem_b') $$), 0,
  'rls: a parent cannot delete another household''s reminder');

-- RLS: kids and anon ---------------------------------------------------------------
select tests.act_as(tests.id_of('kid_a1'));

select is_empty($$ select 1 from chore.reminders $$,
  'rls: a kid sees no reminders');
select is_empty($$ select 1 from chore.reminder_kids $$,
  'rls: a kid sees no reminder kids');
select throws_ok(
  $$ insert into chore.reminders (household_id, days, remind_at)
     values (tests.id_of('house_a'), '{1}', '09:00') $$,
  '42501', null, 'rls: a kid cannot create a reminder');
select is(
  tests.affected_rows($$ update chore.reminders set active = false
                          where id = tests.id_of('rem_a') $$), 0,
  'rls: a kid cannot pause a reminder');
select is(
  tests.affected_rows($$ delete from chore.reminder_kids
                          where reminder_id = tests.id_of('rem_a') $$), 0,
  'rls: a kid cannot take themselves off a reminder');

select tests.act_as_anon();
select is_empty($$ select 1 from chore.reminders $$,
  'rls: anon sees no reminders');

select tests.reset_actor();
select is(
  (select active from chore.reminders where id = tests.id_of('rem_a')), true,
  'rls: rem_a is still active after the denied kid update');
select is(
  (select count(*)::int from chore.reminder_kids where reminder_id = tests.id_of('rem_a')), 2,
  'rls: rem_a still has both kids after the denied kid delete');
select is(
  (select message from chore.reminders where id = tests.id_of('rem_b')), null,
  'rls: rem_b is unchanged after the denied parent update');

-- kid_push_status ----------------------------------------------------------------
-- The seed gives kid_a1 a push subscription and kid_a2 none.
select tests.act_as(tests.id_of('parent_a'));
select results_eq(
  $$ select kid_id, has_push from chore.kid_push_status() order by has_push desc $$,
  $$ values (tests.id_of('kid_a1'), true), (tests.id_of('kid_a2'), false) $$,
  'push status: a parent sees each of their own kids, and only theirs');

select tests.act_as(tests.id_of('kid_a1'));
select throws_ok($$ select * from chore.kid_push_status() $$,
  'P0001', 'only a parent can read push status', 'push status: a kid is refused');

select tests.act_as_anon();
select throws_ok($$ select * from chore.kid_push_status() $$,
  '42501', null, 'push status: anon cannot call it');

-- Grants -------------------------------------------------------------------------
select tests.act_as(tests.id_of('parent_a'));
select throws_ok($$ select * from chore.claim_due_reminders() $$,
  '42501', null, 'grant: a parent cannot call claim_due_reminders');
select throws_ok($$ select chore.ping_reminder_dispatch() $$,
  '42501', null, 'grant: a parent cannot call ping_reminder_dispatch');
select throws_ok($$ select chore.reminders_due() $$,
  '42501', null, 'grant: a parent cannot call reminders_due');

select tests.reset_actor();
select is(
  has_function_privilege('service_role', 'chore.claim_due_reminders(timestamptz)', 'execute'),
  true,
  'grant: the service role can call claim_due_reminders');
select is(
  has_function_privilege('anon', 'chore.claim_due_reminders(timestamptz)', 'execute'),
  false,
  'grant: anon cannot call claim_due_reminders');
select is(
  has_function_privilege('service_role', 'chore.ping_reminder_dispatch(timestamptz)', 'execute'),
  false,
  'grant: the service role cannot call ping_reminder_dispatch');

-- The schedule -------------------------------------------------------------------
select results_eq(
  $$ select schedule, command from cron.job where jobname = 'chore-reminder-dispatch' $$,
  $$ values ('* * * * *'::text, 'select chore.ping_reminder_dispatch()'::text) $$,
  'cron: the dispatch ping runs every minute');

select * from finish();
rollback;
