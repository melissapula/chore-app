# ChoreQuest build log and API reference

> Moved out of CLAUDE.md on 2026-12-06 so it no longer loads into every Claude session.
> `SPEC.md` is still the source of truth. This is the step-by-step build record and the
> endpoint tables as they stood then; check the code for current state.

## Stack

| Layer                      | Choice                                                                         |
| -------------------------- | ------------------------------------------------------------------------------ |
| Database / Auth / Realtime | **Supabase** (Postgres + RLS + Realtime + Auth)                                |
| Backend API + jobs         | **NestJS** (`backend/`)                                                        |
| Frontend                   | **Nuxt** installable **PWA** (`frontend/`)                                     |
| UI components              | **`@mfp-design-system/*`** (Missa's Lit web-component design system, from npm) |
| Native wrapper (later)     | Capacitor                                                                      |

## Repo layout

```
chore-app/
├── SPEC.md                     # design contract — source of truth
├── CLAUDE.md                   # agent working rules
├── DEPLOY.md                   # going-live click-by-click
├── docs/BUILD-LOG.md           # this file
├── backend/                    # NestJS API
├── frontend/                   # Nuxt PWA
└── supabase/
    ├── migrations/             # schema + RLS (run in order)
    └── tests/                  # pgTAP SQL/RLS tests
```

## Build order (from SPEC §8)

- [x] **1. Multi-tenant spine.** households + users + auth + RLS.
      → `supabase/migrations/` holds the schema (in the `chore` schema). Apply it, expose the schema, create a test household.
      → Parent onboards via `bootstrap_household`; parent adds kids via `POST /kids`
      (`backend/src/kids/`, service role). Kid login = username + PIN (see
      `backend/src/kids/kid-auth.ts`, mirrored in `frontend/app/pages/login.vue`).
      Frontend: `/family` (parent roster — add/edit/delete kids, edit own profile,
      co-parent invite), `/dashboard` (role-aware home: parent CTA tiles; kid gets
      the tabbed dashboard, see step 9). `/board` now redirects to `/dashboard`.
- [x] **2. Paid chore state machine.** templates + instances + claim→start→submit→approve.
      → `backend/src/chores/` (templates + spawn) and `backend/src/chore-instances/`
      (the state machine). Auth via `SupabaseAuthGuard`. Atomic claim (compare-and-set) + atomic approve (`approve_paid_instance()` SQL fn, migration 0003).
- [x] **3. Server-authoritative timers.** stored deadlines + per-minute sweep.
  → the sweep runs in `pg_cron` (migration 0030): `chore-timer-sweep` releases lapsed
  claims and marks overdue required chores MISSED; `chore-timer-dispatch` pings
  `POST /timers/dispatch` so the backend pushes "Timer expired" to parents (it replaced
  the NestJS `@Cron` sweep, which slept with the backend on Render free).
- [~] **4. Ledger + balances.** Earnings hit `ledger_entries` on approve
  (`approve_paid_instance()`, migration 0003). Balances are derived (sum of
  deltas): kid sees their **XP total + history** on `/board`; parent sees each
  kid's XP on `/family` and can **Adjust XP** (writes a `parent_adjustment`
  row). Still TODO for full step 4: payout/settle-up flow.
- [x] **5. Required chores + weekly pay gate.** Lifecycle: create/assign a
      required chore (parent `/chores` Required tab → ASSIGNED with a due_date),
      kid marks done on `/board` (→ SUBMITTED), parent confirms (→ CONFIRMED); the
      `pg_cron` sweep marks overdue ASSIGNED → MISSED. Pay gate: parent `/pay` page
      (per-kid week: earnings + required progress + Release/Hold), kid gate nudge
      on `/board`. Gate is computed live; only the release/hold decision persists.
      Follow-up (optional): an end-of-week cron to snapshot/finalize `weekly_gates`
      and reflect "held" weeks in the spendable balance.
- [x] **6. Notes + emojis.** `components/NoteThread.vue` — a parent↔kid note
      thread on a chore instance (quick-emoji reactions + text), RLS-scoped
      (recipient_id = the chore's kid so siblings don't see it). Expandable via a
      💬 toggle on `/chores` (parent live list) and `/board` (kid's active chores).
      Uses the `notes` table (migration 0001) — no new migration.
- [x] **7. Realtime sync + web push.** Realtime: `/board` (kid) and `/chores`
      (parent) subscribe to `chore.chore_instances` (+ `ledger_entries` on the
      board) via Supabase Realtime — instant updates, RLS-scoped; 30s poll is a
      fallback. Migration 0007 adds those tables to the `supabase_realtime`
      publication. Web push (`backend/src/push/`, VAPID via `web-push`): notify
      parents on submit/mark-done + finish-timer expiry (cron), kids on
      approve/confirm. Subscriptions in `push_subscriptions` (migration 0008).
      Frontend: `usePush()` composable + "Enable notifications" on the dashboard;
      SW handlers in `public/sw-push.js`, pulled into the generated PWA SW via
      `pwa.workbox.importScripts`. VAPID keys in `backend/.env` (public key served
      at `GET /push/vapid-public-key`). If keys are unset, push cleanly no-ops.
- [x] **8. Quests + XP.** Personal spend-to-redeem quests + lifetime levels
      (migration 0009: `quests` table, `quest_redeemed` ledger reason,
      `ledger_entries.quest_id`, `redeem_quest()` RPC). Kid `/quests` page (level
      bar, spendable XP, create + track quests); parent redeems ready quests on
      `/family`. Level derived client-side (`~/utils/level.ts`). Weekly bundle
      engine (`~/utils/bundles.ts`): kid enters a target XP on the `/dashboard`
      Side Quest tab (`components/KidDashboard.vue`) → up to 3 distinct bundles
      (fewest / fastest / balanced) over the currently-OPEN pool;
      "Claim these" runs the normal claim flow. (Instance list now joins
      `chores.est_minutes, category`.)
- [x] **9. Guild quests + extras.** Guild quests: `backend/src/guild/` (`GET /guild`
      aggregates progress + per-kid contributions via service role — kids can't read
      siblings' ledgers under RLS; `POST /guild` → `start_guild_quest()`, migration 0023, atomic archive + insert;
      `POST /guild/:id/complete`).
      `/guild` page: family goal, hero progress, **color-coded contribution chart** + legend (dataviz palette). Pace calculator: `~/utils/pace.ts` on `/quests`
      (quests with a deadline show XP/week + green/yellow/red). Chore requests
      (migration 0010, `chore_requests`): `/requests` — kid pitches a chore, parent
      approves (→ creates a paid chore, stamps `chore_id`) / declines. Guild reuses
      `quests` (`scope='guild'`). Lifetime level curve: L1→L2 = 1000 XP, +10%
      compounding per level (`~/utils/level.ts`).
- [x] **9b. Family-management + dashboard UX** (layered on top of 1–9).
      → **Kid tabbed dashboard** (`components/KidDashboard.vue`, rendered on
      `/dashboard`): Main Quest (required + gate nudge), Side Quest (accepted +
      up-for-grabs paid + bundle planner + XP history), Guild Quest (progress +
      contribution chart). `/board` redirects here.
      → **Parent dashboard** (`/dashboard`): CTA tiles (full-width via mfp-button
      `::part(button)`) — Manage chores, Kids' progress, Family, Weekly pay, Guild,
      Chore ideas.
      → **Kids' progress** (`/progress`, parent): each kid's level, quest progress,
      and guild contribution at a glance (client-side; parent RLS + `GET /guild`).
      → **Manage chores** (`/chores`): custom chore not in the dropdown
      (`ChorePicker.vue` pins "Create custom chore" at the top of the filtered
      list), a bigger emoji picker (`EmojiField.vue`), **edit** a template
      (`PATCH /chores/:id`), **archive/unarchive** a template (same PATCH with
      `{ active }` — archived templates drop into an "Archived" section and can't
      be spawned; there's no hard template delete by design), and **remove** a
      live instance from the pool (`DELETE /chore-instances/:id`).
      → **Family** (`/family`): **edit/delete a kid** (`PATCH`/`DELETE /kids/:id`,
      service role — delete cascades via `auth.users`), and a parent **edits their
      own profile** (name/avatar straight to `chore.users` under RLS `id = auth.uid()`).
      → **Reminders** (`/reminders`, parent; migration 0026, `backend/src/reminders/`):
      kids + weekdays + a 05:00-22:00 local time + optional message, CRUD straight to
      PostgREST under RLS (`reminders`, `reminder_kids`). pg_cron runs
      `ping_reminder_dispatch()` every minute; only when one is due does it POST (pg_net)
      to `/reminders/dispatch`, which wakes the backend to `claim_due_reminders()` and
      push each kid who still has open chores. 30-minute late window, once per local day.
      Needs the Vault secrets + `REMINDER_DISPATCH_SECRET` (`DEPLOY.md`); without them
      nothing sends. The form warns about kids with no push (`kid_push_status()`).
- [ ] **10. Polish → Capacitor wrap → store compliance (COPPA, parental gate, privacy).**

> Ship 1–7 to our own family first. Validate the mechanic before paying the store tax.

### Paid-flow API (step 2)

All routes require `Authorization: Bearer <supabase-jwt>` (SupabaseAuthGuard resolves
household + role). The caller must have a `chore.users` row — call the
`bootstrap_household` RPC once after sign-up to create it.

| Method + path                         | Who     | Effect                                                                                                                                                                           |
| ------------------------------------- | ------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `POST /kids`                          | parent  | Add a kid: admin-creates auth user (service role) + `chore.users` row. Username + PIN login.                                                                                     |
| `PATCH /kids/:id`                     | parent  | Edit a kid (service role): name/avatar → `chore.users`; new username/PIN also re-derive the Auth email/password.                                                                 |
| `DELETE /kids/:id`                    | parent  | Delete a kid (service role): admin-delete the Auth user; `auth.users → chore.users` cascade removes their ledger, quests, notes.                                                 |
| `POST /chores`                        | parent  | Create a chore template; optional repeat schedule (`repeat_days`, `repeat_every_weeks`, `repeat_start`) — `spawn_recurring()` + `pg_cron` (migration 0024) spawns it on its days |
| `GET /chores`                         | member  | List household templates                                                                                                                                                         |
| `PATCH /chores/:id`                   | parent  | Edit a template (title, icon, XP, assignee, due, gate, repeat schedule…). `chore_type` is not editable.                                                                          |
| `POST /chores/:id/instances`          | parent  | Spawn a paid instance (→ OPEN)                                                                                                                                                   |
| `GET /chore-instances`                | member  | The household's live pool                                                                                                                                                        |
| `DELETE /chore-instances/:id`         | parent  | Remove a live instance from the pool (RLS `instances_delete_parent`; ledger FK set null preserves earned XP).                                                                    |
| `POST /chore-instances/:id/claim`     | kid     | OPEN → CLAIMED (starts start-timer; atomic race)                                                                                                                                 |
| `POST /chore-instances/:id/start`     | claimer | CLAIMED → IN_PROGRESS (starts finish-timer)                                                                                                                                      |
| `POST /chore-instances/:id/submit`    | claimer | IN_PROGRESS → SUBMITTED                                                                                                                                                          |
| `POST /chore-instances/:id/approve`   | parent  | SUBMITTED → APPROVED + ledger credit (atomic)                                                                                                                                    |
| `POST /chore-instances/:id/release`   | parent  | CLAIMED/IN_PROGRESS/SUBMITTED → OPEN                                                                                                                                             |
| `POST /chore-instances/:id/mark-done` | kid     | ASSIGNED → SUBMITTED (required; the assigned kid)                                                                                                                                |
| `POST /chore-instances/:id/confirm`   | parent  | SUBMITTED → CONFIRMED (required; no ledger)                                                                                                                                      |
| `POST /reminders/dispatch`            | pg_cron | No JWT: `x-reminder-secret` must match `REMINDER_DISPATCH_SECRET` (404 if unset). Claims due reminders (service role) and pushes kids with open chores.                          |
| `POST /timers/dispatch`               | pg_cron | No JWT: same secret and guard as `/reminders/dispatch`. Claims expired finish-timers (service role) and pushes each household's parents.                                         |

`POST /chores/:id/instances` spawns a **paid** instance (→ OPEN) or, for a
required template, an **ASSIGNED** instance to its kid with a `due_date` from
`due_type`. The `pg_cron` sweep (migration 0030) flips ASSIGNED past `due_date` → MISSED.

Weekly pay gate (step 5, `backend/src/weekly-gates/`):

| Method + path               | Who    | Effect                                            |
| --------------------------- | ------ | ------------------------------------------------- |
| `GET /weekly-gates?week=…`  | member | Per-kid gate for a week (computed live from data) |
| `POST /weekly-gates/decide` | parent | Record release/hold → upsert `weekly_gates` row   |

The gate is computed **live** (no end-of-week cron yet): per kid, count their
`gates_pay` required instances due that week (done = CONFIRMED) + sum that week's
`chore_approved` ledger. Only the parent's release/hold **decision** is persisted
(service-role upsert — `weekly_gates` has no insert RLS policy by design).

---
