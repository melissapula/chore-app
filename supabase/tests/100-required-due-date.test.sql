-- required_due_date() (0027): the due instant for a hand-spawned required chore,
-- in the caller's household time zone. Same fixed instants as 080: 2026-11-02
-- is a Monday, Chicago is UTC-6 that week, Tokyo is 15 hours ahead of it.
begin;
\ir helpers/setup.psql

select plan(8);
select tests.seed();
update chore.households set timezone = 'Asia/Tokyo' where id = tests.id_of('house_b');

-- Monday 21:00 in Chicago is already Tuesday 03:00 UTC: a UTC clock would say
-- "end of Tuesday". The household's zone says end of Monday.
select tests.act_as(tests.id_of('parent_a'));
select is(
  chore.required_due_date('end_of_day', '2026-11-03 03:00:00+00'),
  '2026-11-02 23:59:59.999 America/Chicago'::timestamptz,
  'end_of_day: the end of the household''s local day, not the UTC day');
select is(
  chore.required_due_date('end_of_week', '2026-11-03 03:00:00+00'),
  '2026-11-08 23:59:59.999 America/Chicago'::timestamptz,
  'end_of_week: the end of the coming local Sunday');
select is(
  chore.required_due_date('end_of_week', '2026-11-08 18:00:00+00'),
  '2026-11-08 23:59:59.999 America/Chicago'::timestamptz,
  'end_of_week: on a Sunday it is the end of that same day');
select is(
  chore.required_due_date('sometime', '2026-11-03 03:00:00+00'),
  null::timestamptz,
  'an unknown due type gives null');

-- A kid gets their own household's answer too.
select tests.act_as(tests.id_of('kid_a1'));
select is(
  chore.required_due_date('end_of_day', '2026-11-03 03:00:00+00'),
  '2026-11-02 23:59:59.999 America/Chicago'::timestamptz,
  'a kid reads their own household zone');

-- House B is in Tokyo: the same instant is Tuesday 12:00 there.
select tests.act_as(tests.id_of('parent_b'));
select is(
  chore.required_due_date('end_of_day', '2026-11-03 03:00:00+00'),
  '2026-11-03 23:59:59.999 Asia/Tokyo'::timestamptz,
  'each household gets its own zone');

-- Matches what spawn_recurring() writes for the same moment (080 pins that).
select tests.act_as(tests.id_of('parent_a'));
select is(
  chore.required_due_date('end_of_day', '2026-11-02 15:00:00+00'),
  '2026-11-02 23:59:59.999 America/Chicago'::timestamptz,
  'same instant spawn_recurring() writes for an end-of-day chore');

-- Signed out: no household, no answer.
select tests.act_as_anon();
select throws_ok(
  $$ select chore.required_due_date('end_of_day') $$,
  '42501', null, 'anon cannot call it');

select * from finish();
rollback;
