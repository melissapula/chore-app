-- Recurring chores (0024): the recurrence-days check, the household timezone
-- check, spawn_recurring() and its schedule. Every run passes a fixed p_now so
-- the day of the week is known: 2026-11-02 is a Monday, and Chicago is UTC-6
-- that week (DST ended 2026-11-01).
begin;
\ir helpers/setup.psql

select plan(46);
select tests.seed();

-- Fixtures, as postgres. House A (America/Chicago, the default):
--   rec_req      required, kid_a1, end of day,  Mon + Wed, gates pay
--   rec_req_week required, kid_a2, end of week, Mon
--   rec_paid     paid 200,                     Mon + Tue
--   rec_tue      required, kid_a1, end of day,  Tue only
--   rec_archived paid,                         Mon, archived
--   rec_biweekly required, kid_a2, end of day,  Mon, every 2 weeks from Mon 11-09
--   rec_sat      required, kid_a2, end of day,  Sat, every 2 weeks from Wed 11-04
-- House B is in Asia/Tokyo, 15 hours ahead, with a paid chore on Tuesday.
update chore.households set timezone = 'Asia/Tokyo' where id = tests.id_of('house_b');

insert into chore.chores
  (id, household_id, title, chore_type, value_cents, assigned_kid_id, due_type,
   gates_pay, active, recurrence, recurrence_config)
values
  (tests.id_of('rec_req'), tests.id_of('house_a'), 'Make bed', 'required', 0,
   tests.id_of('kid_a1'), 'end_of_day', true, true, 'weekly', '{"days":[1,3]}'),
  (tests.id_of('rec_req_week'), tests.id_of('house_a'), 'Clean room', 'required', 0,
   tests.id_of('kid_a2'), 'end_of_week', false, true, 'weekly', '{"days":[1]}'),
  (tests.id_of('rec_paid'), tests.id_of('house_a'), 'Dishes', 'paid', 200,
   null, null, false, true, 'weekly', '{"days":[1,2]}'),
  (tests.id_of('rec_tue'), tests.id_of('house_a'), 'Feed cat', 'required', 0,
   tests.id_of('kid_a1'), 'end_of_day', false, true, 'weekly', '{"days":[2]}'),
  (tests.id_of('rec_archived'), tests.id_of('house_a'), 'Old chore', 'paid', 100,
   null, null, false, false, 'weekly', '{"days":[1]}'),
  (tests.id_of('rec_b'), tests.id_of('house_b'), 'Sweep', 'paid', 50,
   null, null, false, true, 'weekly', '{"days":[2]}'),
  (tests.id_of('rec_biweekly'), tests.id_of('house_a'), 'Change sheets', 'required', 0,
   tests.id_of('kid_a2'), 'end_of_day', false, true, 'weekly',
   '{"days":[1],"every":2,"start":"2026-11-09"}'),
  (tests.id_of('rec_sat'), tests.id_of('house_a'), 'Mow lawn', 'required', 0,
   tests.id_of('kid_a2'), 'end_of_day', false, true, 'weekly',
   '{"days":[6],"every":2,"start":"2026-11-04"}');

-- Recurrence-days check --------------------------------------------------------
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'once', '{"days":[1]}') $$,
  '23514', null, 'check: a one-time chore cannot carry days');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly') $$,
  '23514', null, 'check: a repeating chore needs days');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly', '{"days":[]}') $$,
  '23514', null, 'check: a repeating chore needs at least one day');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly', '{"days":[7]}') $$,
  '23514', null, 'check: day 7 is out of range');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly', '{"days":["1"]}') $$,
  '23514', null, 'check: a day must be a number');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'daily', null) $$,
  '23514', null, 'check: the unused daily kind is rejected');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly', '{"days":[1],"every":2}') $$,
  '23514', null, 'check: every 2 weeks needs a start date');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly',
             '{"days":[1],"every":5,"start":"2026-11-02"}') $$,
  '23514', null, 'check: every is at most 4');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly', '{"days":[1],"often":true}') $$,
  '23514', null, 'check: an unknown key is rejected');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly', '{"days":[1],"start":"soon"}') $$,
  '23514', null, 'check: start must look like a date');
select throws_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly',
             '{"days":[1],"start":"2026-02-31"}') $$,
  '22008', null, 'check: start must be a real date');
select lives_ok(
  $$ insert into chore.chores (household_id, title, chore_type, recurrence, recurrence_config)
     values (tests.id_of('house_a'), 'x', 'paid', 'weekly',
             '{"days":[1],"every":2,"start":"2026-12-07"}') $$,
  'check: every 2 weeks with a start date is accepted (starts after every run below)');

-- Household timezone check -----------------------------------------------------
select throws_ok(
  $$ update chore.households set timezone = 'Mars/Olympus' where id = tests.id_of('house_a') $$,
  '23514', 'unknown time zone: Mars/Olympus', 'timezone: an unknown zone is rejected');
select is(
  (select timezone from chore.households where id = tests.id_of('house_a')),
  'America/Chicago',
  'timezone: a household defaults to America/Chicago');

-- Monday 09:00 in Chicago, already Tuesday 00:00 in Tokyo ----------------------
select is(chore.spawn_recurring('2026-11-02 15:00:00+00'), 4,
  'spawn: Monday creates rec_req, rec_req_week, rec_paid, and Tokyo''s Tuesday rec_b');

select results_eq(
  $$ select state::text, assigned_to, due_date, gates_pay, value_cents_snapshot, spawned_for
       from chore.chore_instances where chore_id = tests.id_of('rec_req') $$,
  $$ values ('ASSIGNED', tests.id_of('kid_a1'),
             '2026-11-02 23:59:59.999 America/Chicago'::timestamptz, true, 0, '2026-11-02'::date) $$,
  'spawn: required is ASSIGNED to its kid, due at the end of the local day');
select is(
  (select due_date from chore.chore_instances where chore_id = tests.id_of('rec_req_week')),
  '2026-11-08 23:59:59.999 America/Chicago'::timestamptz,
  'spawn: end-of-week required is due at the end of the local Sunday');
select results_eq(
  $$ select state::text, assigned_to, due_date, gates_pay, value_cents_snapshot
       from chore.chore_instances where chore_id = tests.id_of('rec_paid') $$,
  $$ values ('OPEN', null::uuid, null::timestamptz, false, 200) $$,
  'spawn: paid goes into the pool OPEN with the template value');
select is(
  (select spawned_for from chore.chore_instances where chore_id = tests.id_of('rec_b')),
  '2026-11-03'::date,
  'spawn: each household uses its own local date');
select is_empty(
  $$ select 1 from chore.chore_instances where chore_id = tests.id_of('rec_tue') $$,
  'spawn: a chore not scheduled today is skipped');
select is_empty(
  $$ select 1 from chore.chore_instances where chore_id = tests.id_of('rec_archived') $$,
  'spawn: an archived chore is skipped');
select is_empty(
  $$ select 1 from chore.chore_instances where chore_id = tests.id_of('chore_a')
       and spawned_for is not null $$,
  'spawn: a one-time chore is never spawned');

-- No duplicates ----------------------------------------------------------------
select is(chore.spawn_recurring('2026-11-02 15:00:00+00'), 0,
  'rerun: the same moment creates nothing');
select is(chore.spawn_recurring('2026-11-02 20:00:00+00'), 0,
  'rerun: later the same day creates nothing');
select is(
  (select count(*)::int from chore.chore_instances where chore_id = tests.id_of('rec_req')),
  1,
  'rerun: still exactly one rec_req instance');

-- Claim rec_paid so it can't block, then confirm a direct duplicate is refused.
update chore.chore_instances set state = 'CLAIMED', claimed_by = tests.id_of('kid_a1')
 where chore_id = tests.id_of('rec_paid');
select is(chore.spawn_recurring('2026-11-02 21:00:00+00'), 0,
  'rerun: a claimed copy still counts as today''s, so no second one');
select throws_ok(
  $$ insert into chore.chore_instances (household_id, chore_id, state, spawned_for)
     values (tests.id_of('house_a'), tests.id_of('rec_req'), 'ASSIGNED', '2026-11-02') $$,
  '23505', null, 'unique: a second instance for the same chore and date is refused');
select lives_ok(
  $$ insert into chore.chore_instances (household_id, chore_id, state)
     values (tests.id_of('house_a'), tests.id_of('chore_a'), 'OPEN'),
            (tests.id_of('house_a'), tests.id_of('chore_a'), 'OPEN') $$,
  'unique: manual spawns (no spawned_for) never collide');

-- Paid chores don't pile up ----------------------------------------------------
-- Put Monday's rec_paid back in the pool unclaimed; Tuesday must not add another.
update chore.chore_instances set state = 'OPEN', claimed_by = null
 where chore_id = tests.id_of('rec_paid');

select is(chore.spawn_recurring('2026-11-03 15:00:00+00'), 1,
  'Tuesday: only rec_tue is created');
select is(
  (select count(*)::int from chore.chore_instances where chore_id = tests.id_of('rec_paid')),
  1,
  'pile-up: an unclaimed paid copy blocks the next one');

update chore.chore_instances set state = 'CLAIMED', claimed_by = tests.id_of('kid_a1')
 where chore_id = tests.id_of('rec_paid');

select is(chore.spawn_recurring('2026-11-03 16:00:00+00'), 1,
  'pile-up: once the old copy is claimed, today''s copy appears');

-- Local date, not UTC: 03:00 UTC Wednesday is still Tuesday 21:00 in Chicago.
select is(chore.spawn_recurring('2026-11-04 03:00:00+00'), 0,
  'timezone: a Wednesday-in-UTC run is still Tuesday locally, so rec_req waits');

-- Every N weeks ----------------------------------------------------------------
select is_empty(
  $$ select 1 from chore.chore_instances where chore_id = tests.id_of('rec_biweekly') $$,
  'every 2 weeks: nothing spawns before the start date');

select ok(chore.spawn_recurring('2026-11-09 15:00:00+00') >= 0, 'run Monday 11-09');
select is(
  (select array_agg(spawned_for order by spawned_for) from chore.chore_instances
    where chore_id = tests.id_of('rec_biweekly')),
  array['2026-11-09'::date],
  'every 2 weeks: spawns on the start date');

select ok(chore.spawn_recurring('2026-11-16 15:00:00+00') >= 0, 'run Monday 11-16');
select ok(chore.spawn_recurring('2026-11-23 15:00:00+00') >= 0, 'run Monday 11-23');
select is(
  (select array_agg(spawned_for order by spawned_for) from chore.chore_instances
    where chore_id = tests.id_of('rec_biweekly')),
  array['2026-11-09', '2026-11-23']::date[],
  'every 2 weeks: skips the off week, spawns the week after');

-- rec_sat starts on a Wednesday, so its first "on" week is 11-02..11-08.
select ok(chore.spawn_recurring('2026-11-07 15:00:00+00') >= 0, 'run Saturday 11-07');
select ok(chore.spawn_recurring('2026-11-14 15:00:00+00') >= 0, 'run Saturday 11-14');
select is(
  (select array_agg(spawned_for order by spawned_for) from chore.chore_instances
    where chore_id = tests.id_of('rec_sat')),
  array['2026-11-07'::date],
  'every 2 weeks: a mid-week start counts its own week as the first on week');

-- Only the scheduler can call it -----------------------------------------------
select tests.act_as(tests.id_of('parent_a'));
select throws_ok($$ select chore.spawn_recurring() $$,
  '42501', null, 'grant: a parent cannot call spawn_recurring');

select tests.act_as(tests.id_of('kid_a1'));
select throws_ok($$ select chore.spawn_recurring() $$,
  '42501', null, 'grant: a kid cannot call spawn_recurring');

select tests.act_as_anon();
select throws_ok($$ select chore.spawn_recurring() $$,
  '42501', null, 'grant: anon cannot call spawn_recurring');

select tests.reset_actor();
select is(
  has_function_privilege('service_role', 'chore.spawn_recurring(timestamptz)', 'execute'),
  false,
  'grant: the service role cannot call spawn_recurring');

-- The schedule -----------------------------------------------------------------
select results_eq(
  $$ select schedule, command from cron.job where jobname = 'chore-spawn-recurring' $$,
  $$ values ('*/15 * * * *'::text, 'select chore.spawn_recurring()'::text) $$,
  'cron: spawn_recurring runs every 15 minutes');

select * from finish();
rollback;
