-- Removing a kid (0029): their required chores and instances go with them, so the
-- `required_has_assignee` check no longer blocks the delete. Paid chores stay.
begin;
\ir helpers/setup.psql

select plan(7);
select tests.seed();

-- kid_a1 owns a required chore with a live instance; kid_a2 owns another.
insert into chore.chores (id, household_id, title, chore_type, assigned_kid_id, due_type)
values (tests.id_of('req_a1'), tests.id_of('house_a'), 'Make bed', 'required',
        tests.id_of('kid_a1'), 'end_of_day'),
       (tests.id_of('req_a2'), tests.id_of('house_a'), 'Feed cat', 'required',
        tests.id_of('kid_a2'), 'end_of_day');
insert into chore.chore_instances
  (id, household_id, chore_id, state, assigned_to, due_date)
values (tests.id_of('req_inst_a1'), tests.id_of('house_a'), tests.id_of('req_a1'),
        'ASSIGNED', tests.id_of('kid_a1'), now() + interval '1 day');

-- A paid chore that names kid_a1 (the API doesn't stop that today).
update chore.chores set assigned_kid_id = tests.id_of('kid_a1')
 where id = tests.id_of('chore_a');

-- The path the admin API takes: delete the Auth user, cascade to chore.users.
select lives_ok(
  $$ delete from auth.users where id = tests.id_of('kid_a1') $$,
  'deleting a kid who owns a required chore succeeds');

select is((select count(*)::int from chore.users where id = tests.id_of('kid_a1')),
  0, 'the kid''s profile is gone');
select is((select count(*)::int from chore.chores where id = tests.id_of('req_a1')),
  0, 'their required chore is deleted');
select is((select count(*)::int from chore.chore_instances where id = tests.id_of('req_inst_a1')),
  0, 'its instance is deleted with it');
select is((select count(*)::int from chore.chores where id = tests.id_of('req_a2')),
  1, 'a sibling''s required chore is untouched');
select is((select assigned_kid_id from chore.chores where id = tests.id_of('chore_a')),
  null::uuid, 'a paid chore that named the kid stays, unassigned');

-- The trigger function is not callable through the API.
select tests.act_as(tests.id_of('parent_a'));
select throws_ok(
  $$ select chore.delete_kid_required_chores() $$,
  '42501', null, 'authenticated cannot call the trigger function');

select * from finish();
rollback;
