# CLAUDE.md

ChoreQuest: a multi-tenant family chore tracker reskinned as a light RPG (XP = cents, quests,
guild quests), shipped as an installable Nuxt PWA with a NestJS backend on Supabase.
**`SPEC.md` is the source of truth.** If code and spec disagree, fix one deliberately, and update
`SPEC.md` in the same commit when behavior changes. The step-by-step build record and the API
endpoint tables are in `docs/BUILD-LOG.md`.

## Non-negotiable design pillars (SPEC §1)

- **Virtual balance, not real money.** The app is a ledger; parents settle up in real life.
- **Multi-tenant.** One account = one household, isolated by RLS on `household_id`.
- **Server-authoritative timers.** Timers are stored deadlines; the UI only renders `deadline - now`.
- **Ledger-derived balances.** `ledger_entries` is append-only; a balance is `sum(delta_cents)`.

Two chore flows share `chore_instances` with different states:
paid `OPEN → CLAIMED → IN_PROGRESS → SUBMITTED → APPROVED`;
required `ASSIGNED → SUBMITTED → CONFIRMED`, or `→ MISSED` at the due date.

## UI

Use the `@mfp-design-system` Lit components (`<mfp-button>`, `<mfp-input>`, ...), installed via
the `all` meta-package and registered client-side in `frontend/app/plugins/design-system.client.ts`.
Nuxt knows the `mfp-` prefix through `vue.compilerOptions.isCustomElement` in `nuxt.config`.
Theming is CSS variables: base tokens (`@mfp-design-system/tokens/css`) load first, then
`frontend/app/assets/css/theme-playful.css` (grape-purple brand, candy-bright status colors, chunky
rounded shapes, Nunito). Restyle by overriding semantic tokens there; don't hard-code colors. The
theme could later move into the design system as `themes/playful.css`.

## Supabase: own project, `chore` schema

The app has its own Supabase project, **`chore-app`** (ref `zprcjssywblfejexqnnx`),
in the **MFP Studios** organization on the free plan. Until 2026-12 it shared the
Frula project, which is why the tables live in a dedicated **`chore` schema** rather
than `public`. The schema name stayed when the app moved, so the code didn't change.

The CLI must be logged in (`npx supabase@2 login`) as the account that owns the MFP
Studios org, or `link`, `db push` and type generation can't see the project.

The free plan pauses a project after about a week with no activity and has no real
backups. Upgrade the org to Pro before the app goes public.

Consequences to remember:

- Every DB call targets the `chore` schema. Backend clients set `db.schema = 'chore'`;
  the frontend Supabase module sets `clientOptions.db.schema = 'chore'`. So
  `.from('households')` → `chore.households` automatically.
- RPCs: `supabase.schema('chore').rpc('bootstrap_household', {...})`.
- **One-time manual step:** after applying the migrations, expose the schema —
  Supabase Dashboard → Project **Settings → Data API → Exposed schemas** → add
  `chore`. (Older docs said Settings → API; the dashboard moved it under Data API.)
  Without this, PostgREST rejects every `chore.*` request (HTTP 406, `PGRST106`
  "Invalid schema: chore").

## Conventions (keep these)

- **RLS is the security boundary, not the API.** Every table carries `household_id`
  and is protected by policies. The backend uses the user's JWT so RLS applies;
  only trusted server jobs (the cron sweep) use the service role.
- **Timers = stored deadlines.** Write `start_deadline` / `finish_deadline` /
  `due_date` at transition time. The cron sweep compares them to `now()`. Never
  trust a client-reported elapsed time.
- **Money lives in the ledger.** To change a balance, append a `ledger_entries`
  row. The weekly gate governs _payout release_, not whether money was earned.
- **State transitions are server-side and validated.** A transition checks the
  current state before writing the next one (no illegal jumps). Because the
  frontend can hit PostgREST directly, this is enforced in the DB, not just the
  API: RLS lets only **parents** `UPDATE chore_instances` (approve/confirm/
  release), and every **kid** transition (claim/start/submit/mark-done) runs
  through a `SECURITY DEFINER` RPC (`claim_instance` etc., migration 0011) that
  locks the row, re-authorizes the caller, and validates state. Never add a kid
  write path that bypasses those RPCs. Self-edits to `users` can't change
  `role`/`household_id` (pinned in `users_update_self`).
- **Update `SPEC.md` in the same commit when you change behavior.** The spec leads.
- **Phone-first — keep it mobile-friendly.** The app is used mostly on phones (an
  installable PWA). Pages use `.wrap { max-width: ~32rem; padding: 0 1rem }` so they
  reflow to phone width with no horizontal scroll — never let a page overflow at
  360px. Tappable controls need a ≥44×44px hit area; small icon buttons
  (`.notes-toggle` / `.edit-btn`) + nav `.tab`s get topped up to 44px by a global
  rule in `theme-playful.css` (it only sets min-size/display/alignment, so it
  layers on scoped styles without `!important` — keep control class names in sync
  there). `<mfp-button>` gets its 44px from the same file by raising
  `--size-control-md` on the host element only (the base token is 40px, and
  avatars, inputs and selects read it too). Mobile/PWA `<meta>` (theme-color,
  apple-*) lives in `nuxt.config` `app.head`.
- **Regenerate the frontend DB types after every migration.** `npm run typecheck`
  (vue-tsc) checks Supabase queries against `frontend/app/types/database.types.ts`,
  the path `@nuxtjs/supabase` reads. Without that file the client is typed
  `Database = unknown` and every table becomes `never`. After applying a migration, run
  `npx supabase@2 gen types typescript --project-id zprcjssywblfejexqnnx --schema chore > frontend/app/types/database.types.ts`
  (needs `npx supabase@2 login` once, in a real terminal) and commit it with the migration.
- **Pre-commit hook (husky + lint-staged).** On commit, `.husky/pre-commit` runs
  lint-staged inside `backend/` and `frontend/` separately (monorepo — each uses
  its own ESLint config + binaries). Staged code gets `eslint --fix` + `prettier
--write`. Root-level docs aren't auto-formatted; run `npm run format` for that.
- **Backend e2e uses the local Supabase stack (`supabase/config.toml`), never the
  live project.** The harness (`backend/test/e2e-harness.ts`) refuses any
  `SUPABASE_URL` that isn't `127.0.0.1`/`localhost`, because `ConfigModule` would
  otherwise fill missing keys from `backend/.env`.
- **A migration that touches RLS or an RPC ships with pgTAP coverage** in
  `supabase/tests/`, same local stack. `001-rls-enabled.test.sql` pins every
  table's exact policy set, so adding or dropping a policy fails it until the
  test is updated — that is intended.
- **Node 24 is pinned** in the root `.nvmrc` (CI + Render) and `engines.node: "24.x"`
  in all three `package.json` files (Vercel, Railway). Bump them together.

---

## How to run and test

Checks (run from each package):

- Backend: `cd backend && npm run lint && npx tsc --noEmit -p tsconfig.json && npm test`
- Frontend: `cd frontend && npm run lint && npm run typecheck && npm test`
- One test file: `npx jest path/to/file.spec.ts` (backend) or `npx vitest run path/to/file.test.ts` (frontend)

```bash
# Backend
cd backend && npm run start:dev

# Frontend
cd frontend && npm run dev
```

Backend e2e (needs Docker): `npx supabase@2 start` from the repo root, export the
keys it prints as `SUPABASE_URL`, `SUPABASE_ANON_KEY` and
`SUPABASE_SERVICE_ROLE_KEY`, then `cd backend && npm run test:e2e`. CI runs the
same specs in the `backend-e2e` job.

SQL/RLS tests (needs Docker): `npx supabase@2 db start` from the repo root, then
`npx supabase@2 test db`. Each file in `supabase/tests/` pulls in the shared
helpers (`helpers/setup.psql`) and rolls back. CI runs the same in the
`db-tests` job.

Environment: copy `backend/.env.example` → `backend/.env` and
`frontend/.env.example` → `frontend/.env`, then fill in Supabase URL + keys.
Against the live project the frontend also needs `NUXT_PUBLIC_TURNSTILE_SITE_KEY`
(CAPTCHA is enforced; without it login fails). Never commit `.env`.

## How to deploy

See **`DEPLOY.md`** — the click-by-click for going live. Backend has two paths:
**Render free tier** (sleeps when idle — fine for family testing; the per-minute
timer sweep just won't run reliably, which is background hygiene, not the core
loop) or **Railway** always-on for real (`backend/railway.json` pins build/start).
Frontend → **Vercel** (free); Supabase already hosted. The one gotcha to remember:
deploy the backend first for its URL, then set the frontend's `API_BASE` to it and
the backend's `FRONTEND_ORIGIN` to the Vercel URL (the backend refuses to boot in
prod without `NODE_ENV=production` + `FRONTEND_ORIGIN`), and add the Vercel URL to
Supabase Auth → URL Configuration so email links redirect back. Long-term, moving
the sweep to Supabase **`pg_cron`** removes the always-on requirement entirely.
