-- ============================================================================
-- Chore App — 0029 removing a kid removes their required chores
--
-- A required chore belongs to exactly one kid (`chores.assigned_kid_id`, with
-- the `required_has_assignee` check). That column's foreign key is
-- `on delete set null`, so deleting a kid tried to null the assignee on their
-- required chores, the check rejected it, and the whole delete failed: a parent
-- could not remove a kid who had a required chore.
--
-- Deleting the kid already deletes their ledger, quests and notes (SPEC §2), so
-- their required chores go too: a BEFORE DELETE trigger on chore.users deletes
-- the kid's required templates, and their instances follow through
-- `chore_instances.chore_id on delete cascade`. Paid templates keep the
-- `set null` (a paid chore isn't owned by one kid), which is why this is a
-- trigger and not a cascade on the foreign key.
--
-- It fires for every path that deletes a user, including the auth.users
-- cascade from the admin API. SECURITY DEFINER so it works whichever role
-- performs the delete (the admin API runs as supabase_auth_admin).
-- ============================================================================

create or replace function chore.delete_kid_required_chores()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from chore.chores
   where assigned_kid_id = old.id
     and chore_type = 'required';
  return old;
end;
$$;

revoke execute on function chore.delete_kid_required_chores() from public, anon, authenticated;

create trigger users_delete_required_chores
  before delete on chore.users
  for each row execute function chore.delete_kid_required_chores();
