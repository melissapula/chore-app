-- pay_week() (0028): the pay gate's Monday-to-Monday week in the caller's
-- household time zone. Same fixed instants as 100: 2026-11-02 is a Monday,
-- Chicago is UTC-6 that week, Tokyo is 15 hours ahead of it.
begin;
\ir helpers/setup.psql

select plan(8);
select tests.seed();
update chore.households set timezone = 'Asia/Tokyo' where id = tests.id_of('house_b');

-- Sunday 21:00 in Chicago is already Monday 03:00 UTC: a UTC clock would say
-- "the week of Nov 9". The household's zone says it is still the week of Nov 2.
select tests.act_as(tests.id_of('parent_a'));
select results_eq(
  $$ select week_start, starts_at, ends_at
       from chore.pay_week(null, '2026-11-09 03:00:00+00') $$,
  $$ values ('2026-11-02'::date,
             '2026-11-02 00:00 America/Chicago'::timestamptz,
             '2026-11-09 00:00 America/Chicago'::timestamptz) $$,
  'current week: Monday to Monday in the household zone, not UTC');

select is(
  (select week_start from chore.pay_week('2026-11-05')),
  '2026-11-02'::date,
  'a mid-week date gives that week''s Monday');
select is(
  (select week_start from chore.pay_week('2026-11-08')),
  '2026-11-02'::date,
  'a Sunday belongs to the week that started the Monday before');
select is(
  (select week_start from chore.pay_week('2026-11-09')),
  '2026-11-09'::date,
  'a Monday starts its own week');

-- 2026-11-01 is the US fall-back: that week is 7 days and 1 hour long.
select is(
  (select ends_at - starts_at from chore.pay_week('2026-10-28')),
  interval '7 days 1 hour',
  'the week across a DST change still ends at local midnight');

-- A kid gets their own household's answer too.
select tests.act_as(tests.id_of('kid_a1'));
select is(
  (select starts_at from chore.pay_week('2026-11-05')),
  '2026-11-02 00:00 America/Chicago'::timestamptz,
  'a kid reads their own household zone');

-- House B is in Tokyo.
select tests.act_as(tests.id_of('parent_b'));
select is(
  (select starts_at from chore.pay_week('2026-11-05')),
  '2026-11-02 00:00 Asia/Tokyo'::timestamptz,
  'each household gets its own zone');

-- Signed out: no household, no answer.
select tests.act_as_anon();
select throws_ok(
  $$ select * from chore.pay_week() $$,
  '42501', null, 'anon cannot call it');

select * from finish();
rollback;
