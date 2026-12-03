-- ============================================================================
-- Chore App — 0025 only kids can claim
--
-- claim_instance (0011, last redefined in 0021) checked household, chore type,
-- state and eligibility, but not the caller's role. A paid chore with no
-- eligibility list is open to every household member, so a parent could claim
-- it, then start and submit it as its claimer. SPEC §2: "any eligible kid can
-- claim". The RPC now refuses any caller whose role isn't kid.
--
-- Same body as 0021 plus the role check, which runs right after the
-- household-member check so a parent learns why before any instance lookup.
-- create or replace keeps the existing grants (0011).
-- ============================================================================

create or replace function chore.claim_instance(p_instance_id uuid)
returns chore.chore_instances
language plpgsql security definer set search_path = '' as $$
declare
  inst        chore.chore_instances;
  ch          chore.chores;
  hh          chore.households;
  caller_hh   uuid;
  caller_role chore.user_role;
  timer_min   int;
  is_lapsed   boolean;
begin
  select household_id, role into caller_hh, caller_role
    from chore.users where id = auth.uid();
  if caller_hh is null then raise exception 'not a household member'; end if;
  if caller_role <> 'kid' then
    raise exception 'only a kid can claim a chore';
  end if;

  select * into inst from chore.chore_instances
    where id = p_instance_id for update;
  if inst.id is null then raise exception 'instance not found'; end if;
  if inst.household_id <> caller_hh then
    raise exception 'instance belongs to another household';
  end if;

  select * into ch from chore.chores where id = inst.chore_id;
  if ch.chore_type <> 'paid' then
    raise exception 'only paid chores are claimable';
  end if;
  -- coalesce: a null deadline must read as "not lapsed", never as unknown.
  is_lapsed := coalesce(inst.state = 'CLAIMED' and inst.start_deadline <= now(), false);
  if inst.state <> 'OPEN' and not is_lapsed then
    raise exception 'someone else just claimed this chore';
  end if;
  -- Eligibility (SPEC §3b): null list = open to all; else caller must be listed.
  if ch.eligible_kid_ids is not null
     and not (auth.uid() = any (ch.eligible_kid_ids)) then
    raise exception 'this chore is not available to you';
  end if;

  select * into hh from chore.households where id = inst.household_id;
  timer_min := coalesce(ch.start_timer_mins, hh.default_start_timer_mins);

  update chore.chore_instances
     set state          = 'CLAIMED',
         claimed_by     = auth.uid(),
         claimed_at     = now(),
         start_deadline = now() + make_interval(mins => timer_min)
   where id = p_instance_id
   returning * into inst;
  return inst;
end;
$$;
