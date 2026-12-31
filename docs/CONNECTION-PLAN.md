# Connection Plan: Staff Website ↔ Owner Mobile App

Date: 2026-12-31
Decision (Lester): same website project, different Supabase database
project for staging (`carepaws-staging` — the mobile app is already
connected to it). Production stays untouched.
Status: **APPLIED to staging 2026-12-31 ~22:16–22:25 +08**
(Lester approved: apply + realtime + provision staff + deploy
staging website). Migrations 00–12 applied to `carepaws-staging`
only and recorded in `supabase_pure_migrations`; counts unchanged
(Client 69, Pet 20, Appointment 14, Announcement 1; auth users
68→72 = 4 staff). Announcement proof passed in a rolled-back
transaction (draft invisible to customer session → send APP_USERS
→ visible → undo → delete; no test row left). Staff provisioned
INVITED: Super Admin `superadmin@example.com` + 3 legacy staff
(`@example.invalid` login IDs), set-password links in private
`.local-tools/staging-provision-links.txt` (expire ~23:21 +08
2026-12-31). Staging website:
https://carepaws-git-staging-carepaws-connect-gm-60a5.vercel.app
(branch `staging/carepaws-connect` in eironnn/Staff-Dashboard,
env scoped to that branch, login 200, no Turnstile; staging Auth
captcha OFF, sign-ups disabled, site URL set to staging).
Production untouched (deployment + counts verified). Next:
Lester sets Super Admin password via link, signs in on staging
website, sends announcement (App users), checks mobile app.

Update 2026-12-31 ~22:39 +08: Lester sent "Test ni lester"
(SENT, ALL, IN_APP) from the staging website, then approved
announcement → mobile notification fan-out. Migration 13
(`20270101001300_staging_13_announcement_notification_fanout.sql`)
applied to staging only: trigger on Announcement creates one
`CustomerNotification` (kind `announcement`, route
`/announcements`, per-client `sourceRef` dedupe, params with
title/body) per deliverable client (auth account, not disabled)
when SENT + IN_APP; undo/delete removes rows; draft/scheduled
and non-IN_APP channels create none. Backfill created 52 rows
for "Test ni lester" (ALL) and 52 for the existing "Hi"
(APP_USERS) — 52 of 69 clients are deliverable (68 with auth
accounts, 17 disabled). Tests 72/72. Simulated customer session
reads own 2 announcement notifications, others 0; re-sync
idempotent; production untouched. Caveat: whether the mobile
app renders the `announcement` kind is unverified — rows exist
with title/body params and realtime is on, but a kind-filtering
app would need an update to display them. Next: Lester checks
the app notification list for "Test ni lester" (refresh vs live).

## What already exists (checked 2026-12-31)

Two Supabase projects on the account, both Tokyo, both healthy:

- `carepaws` (production) — staff website live on pure Supabase:
  `profiles`, `permission_overrides`, `bootstrap()` + 122 write RPCs,
  5 staff accounts, 6 demo clients. No owner login.
- `carepaws-staging` (created 2026-12-26) — NOT empty. It already
  has a customer/mobile backend:
  - 55 public tables, 39 RLS policies, 25 functions
  - `Client.authUserId` + `customerId` (owner login identity exists)
  - `current_client_id()`, `owns_pet()`, `book_appointment()`,
    `cancel_appointment()`, `reschedule_appointment()`,
    `reserve_order()`, `notify_customer()`, reminder triggers
  - Customer tables: `CustomerNotification`, `Offer`, `HelpEntry`,
    `AppRelease`, `customer_products`, `customer_staff_directory`,
    AI tables (`AiKnowledgeEntry`, `AiTriageAttempt`, ...)
  - Data: 69 clients, 68 auth users, 20 pets, 14 appointments,
    3 staff `User` rows, 37 customer notifications
    (last auth user 2026-12-29, last appointment 2026-12-28)

So the owner/mobile side was already built against staging.
The missing piece is the staff website side.

## The gap

The staff website (pure-Supabase build) cannot run against staging
yet. Staging is missing everything the website needs:

- No `profiles` / `permission_overrides` / `rpc_rate_limits` tables
- No `bootstrap()` read RPC and none of the 122 staff write RPCs
- No `PromoCode` / `PromoRedemption` tables
- Staff accounts exist only as 3 legacy `User` rows, no Supabase
  Auth staff profiles
- Schema drift both ways: staging has extra customer/AI columns
  and tables production does not have

Pointing the website env at staging today would break login and
every screen. Production is unaffected either way.

## Options

### A. Add the staff layer to staging (recommended)
Apply the website's Supabase migrations to staging additively:
profiles + RLS + bootstrap + write RPCs + promo tables, provision
staff accounts in staging Auth, deploy the same website code as a
staging instance with staging env vars. Mobile/customer features
already in staging stay as they are. Then run the proof test:
owner books on mobile → staff sees it on the staging website.

Risk: migration conflicts where staging schema drifted (extra
columns/tables, missing promo). Needs a diff pass first, local
tests, and a backup/snapshot decision before applying.

### B. Rebuild staging from production, then add owner layer
Wipe staging, clone production schema + seed, then port the
customer/mobile features (authUserId, book_appointment, etc.)
on top. Cleaner single schema, but destroys the existing staging
data (69 clients, 68 auth users) and whatever mobile work depends
on it. Only if that data is disposable test data.

### C. Keep both schemas, sync by hand
Website stays on production DB, mobile stays on staging DB, and
the "connection" is faked for the demo. Not a real connection;
not recommended.

## Proof test (after option A)

Primary test (Lester, 2026-12-31): an announcement made in the
website appears in the mobile app.

1. Staff signs in on the staging website.
2. Staff creates and sends an announcement (audience APP_USERS
   or ALL).
3. The announcement row lands in staging `Announcement`.
4. The mobile app (already connected to staging) shows it —
   check whether it needs refresh/re-login or updates live.
5. Delete/undo on the website removes it from mobile.
6. Production website and database verified untouched.

Secondary regression: owner booking on mobile still works and
shows on the staging website.

## Decisions

- Option A chosen ("we will use that carepaws-staging", "lets do
  this"): add the staff layer to staging additively. Staging data
  is live mobile data and is preserved.
- Remaining at apply time: optional realtime migration 12 yes/no;
  Super Admin profile in staging yes/no; Turnstile captcha stays
  OFF in staging unless the mobile app sends captcha tokens
  (enabling it would otherwise break mobile password login).
- Repo contents: scaffold + migrations/docs for now; moving the
  full Android app into `eironnn/CarePaws` is still open.
- Note: staging uses the 2nd free-plan Supabase slot, so
  PresyoCheck/BantayBaha cannot start on Supabase until a slot
  frees up.

- 2026-12-31 late fix batch (migrations 15–18): mobile→staff
  notifications, invite flow, medical release, scheduled
  announcements, reservation expiry + presence crons/heartbeat,
  website products visible in mobile shop by default. See
  CONNECTIVITY-AUDIT.md "Fix batch applied" for verdict changes.
  Production port of the website wiring + DB triggers is a
  separate Lester-approved step; production untouched.
