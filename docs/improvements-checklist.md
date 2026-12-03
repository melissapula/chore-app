# ChoreQuest improvements checklist

Created 2026-12-02. Work through one item at a time, each on its own branch and PR,
with `SPEC.md` updated in the same PR.

## Suggested order

| Order | Item                            | Why here                                                       |
| ----- | ------------------------------- | -------------------------------------------------------------- |
| 1st   | #5 New chores                   | Small and low-risk; adds to the list #1 merges                 |
| 2nd   | #1 One shared chore list        | Everything later that picks a chore uses this list             |
| 3rd   | #4 Recurring chores             | Partly built already; adds the scheduler #3 reuses             |
| 4th   | #3 Parent-set reminders         | Reuses web push (step 7) and the scheduler from #4             |
| 5th   | #2 Progress reports             | Read-only; better once the other items create the data         |
| 6th   | #6 New-user tour                | Last, so it shows the finished pages                           |


---

## #5 Add new chores with game-style names

- [x] Clean window sills
- [x] Change bed sheets
- [x] Clean microwave
- [x] Clean oven
- [x] Clean fridge: inside / outside
- [x] Clean dishwasher: inside / outside
- [x] Hunt for dishes (collect dishes from every room and bring them to the sink)
- [x] Clean couch cushions
- [x] Shovel snow: deck / porch / driveway / sidewalk
- [x] Sweep garage floor
- [x] Walk the dogs
- [x] Clean litter boxes
- [x] **Decided:** separate chores, each with its own XP
- [x] **Decided:** "Walk the dogs" replaces the old "Walk the dog" preset
- [x] **Decided:** paid picker only for now (#1 merges the lists); oven pre-ticks risky
- [x] Draft fun names + emojis for approval (approved 2026-12-02)

## #1 Required chores use the same list as paid chores

- [x] Merge `REQUIRED_PRESETS` (`frontend/app/pages/chores.vue`) and the paid list
      (`frontend/app/components/ChorePicker.vue`) into one list
      (`frontend/app/utils/chorePresets.ts`)
- [x] Use the same multi-select picker on the Required tab (no XP there)
- [x] **Decided:** list lives in code for now; a database list parents can edit in the
      app is its own follow-up ticket
- [x] **Decided:** every preset shows on both tabs

## #4 Recurring chores (required and paid)

- [x] Move the existing recurrence work to its own branch (`feat/recurring-chores`)
- [x] Specific weekdays, e.g. make your bed Mon-Fri
- [x] Every N weeks, e.g. change sheets every other Saturday (needs a start date)
- [x] Paid chores that open up on a schedule, e.g. vacuum the basement available every Monday
- [x] Recurrence picker in the create and edit forms (`components/RepeatField.vue`)
- [x] Show the schedule on the chore card ("🔁 every other Sat")
- [x] Update SPEC, add pgTAP + e2e tests, regenerate DB types
- [x] **Decided:** every 1-4 weeks; the start date's Monday-to-Sunday week is the first "on" week
- [x] Apply migration 0024 to the live project after the PR merges (turns on `pg_cron`)
      (applied 2026-12-02; live history lists 0001-0025)

## #3 Chore reminders set by parents

- [x] Parent picks the kid(s), days, time, and an optional message
- [x] Scheduled job sends a web push at that time in the household's timezone
- [x] **Decided:** only when chores are still open (2026-12-03)
- [x] Handle a kid who hasn't enabled notifications (show it to the parent)
- [x] New table + RLS + pgTAP tests
- [ ] Apply migration 0026 to the live project after the PR merges, then the one-time
      Vault + `REMINDER_DISPATCH_SECRET` step in `DEPLOY.md` (turns on `pg_net`)

## #2 Progress report (parents and kids)

- [ ] Date range: day / week / month / year / custom from-to
- [ ] Shows chores completed (paid + required), XP earned and spent, missed chores
- [ ] Kids see only their own report; parents pick any kid or the whole family
- [ ] **Decide:** screen only, or also printable/exportable

## #6 Guided tour for new users

- [ ] Separate parent tour and kid tour
- [ ] A stop on each main page explaining what it's for
- [ ] Runs on first login; a "Replay tour" button brings it back
- [ ] Accessible: keyboard, screen reader, works on phone screens
- [ ] **Decide:** library or custom-built (check what fits first)

---

## Parked

- **Phone downtime control** — skipped for now (2026-12-02). Not possible from a PWA;
  revisit after the Capacitor wrap. iPhone would use Apple's Screen Time API (Family
  Controls); Android has no public Family Link API.
