# Staging Apply Checklist — staff layer on carepaws-staging

Status: **APPLIED 2026-12-31 ~22:16–22:25 +08** on Lester's
approval (migrations 00–12 incl. realtime, staff provisioned,
staging website deployed — see CONNECTION-PLAN.md status).
§0–§5 done; §7 proof partially done at SQL level (rolled-back
transaction: draft invisible → SENT APP_USERS visible to customer
session → undo → delete). Remaining §7: Lester's real website
send + mobile app check. Production untouched throughout.

Update 2026-12-31 ~22:39 +08: migration 13 (announcement →
mobile notification fan-out) applied to staging on Lester's
approval, backfill 52 + 52 rows for the two SENT announcements,
tests 72/72, simulated customer session verified own-only
visibility. Remaining: Lester confirms the notification renders
in the mobile app (kind `announcement` rendering unverified).

Primary proof test: staff sends an announcement on the staging
website → it appears in the mobile app. Booking is a secondary
regression check.

## 0. Before anything (baseline + safety)

- [ ] Confirm target project name/ref out loud: `carepaws-staging`
      / `ywwochqldfvkqupqanpd`. Never run these files against
      production (`lxhwaeehwvwwadsvfblg`).
- [ ] Mobile regression baseline (before): on the real app,
      owner login works; own pets + appointments load; existing
      SENT announcement visible; booking flow opens. Note results.
- [ ] Snapshot counts (read-only): Client 69, auth users 68,
      Pet 20, Appointment 14, Announcement 1 (2026-12-31 values;
      re-check at apply time).
- [ ] Backup decision: free tier has no PITR. Minimum: record the
      counts above + keep this repo's migration files; the change
      is additive, rollback is in §8. Optional: `pg_dump` staging
      schema+data via direct connection before applying.

## 1. Apply migrations (in order, one file at a time)

Apply via Supabase SQL editor or Management API
`POST /v1/projects/ywwochqldfvkqupqanpd/database/query`, one file
per request, stop on first error. Record each in
`public.supabase_pure_migrations` (created by file 01):
`insert into public.supabase_pure_migrations(name) values ('<file>');`

1. `20270101000000_staging_00_enum_additions.sql` — **standalone,
   first** (enum values can't be used in the transaction that
   adds them).
2. `20270101000100_staging_01_base_schema_gap.sql` — missing
   enums/columns/tables/FKs/indexes, Invoice.status conversion,
   Service.role backfill, Branch seed. Guarded/idempotent.
3. `20270101000200_staging_02_foundation_profiles.sql`
4. `20270101000300_staging_03_staff_rls_policies.sql` — staff
   policies alongside customer policies; **no revokes** (mobile
   grants preserved). Verify after: `announcement_customer_read`
   still exists next to `rls_select_announcement`.
5. `20270101000400_staging_04_provisioning.sql`
6. `20270101000500_staging_05_bootstrap.sql`
7. `20270101000600_staging_06_phase4a_appointments.sql`
8. `20270101000700_staging_07_phase4b_clinical_comms.sql` —
   staff reminders land as `staff_generate_reminders()`; customer
   `generate_reminders()` + hourly cron untouched. Verify cron
   job `carepaws-generate-reminders` still active after.
9. `20270101000800_staging_08_phase4c_commerce_admin.sql`
10. `20270101000900_staging_09_phase5_security_parity.sql`
11. `20270101001000_staging_10_provisioning_grants.sql`
12. `20270101001100_staging_11_authenticated_schema_usage.sql`
13. Optional, only if Lester wants realtime announcements and
    the app subscribes: `20270101001200_staging_12_optional_realtime_announcement.sql`.
    Without it, announcements appear on app refresh/re-open
    (Announcement is not in the realtime publication today).

Excluded on purpose: production demo-date refresh migration
(staging data is real mobile data).

Post-apply SQL checks (read-only): profiles/permission_overrides
exist; `bootstrap` + `staff_generate_reminders` exist; customer
`generate_reminders` still service_role-only; counts unchanged
(Client/auth/Pet/Appointment/Announcement); Announcement policies
= customer + staff; Invoice.status is InvoiceStatus.

## 2. Mobile regression (immediately after migrations)

- [ ] Owner login, own pets/appointments, existing announcement,
      booking screen — same as baseline. Any break = stop, §8.
- [ ] Customer session cannot call staff RPCs (bootstrap denied)
      — optional API-level check.

## 3. Staging Auth config (careful: shared with mobile)

Current staging: sign-ups **disabled**, email provider on,
password min 6, captcha off, site_url `http://localhost:3000`,
OTP 8 digits/3600s. Production website settings: sign-ups off,
password min 12 + upper/lower/digit/symbol, Turnstile captcha on.

- [ ] Keep sign-ups disabled (staff accounts are provisioned;
      mobile accounts already exist). If mobile registration must
      stay open, STOP — that contradicts current staging config;
      confirm with Lester first.
- [ ] Password policy: raising min length to 12 + character
      classes affects **new/changed** passwords only (staff
      provisioning + mobile password changes), not existing
      logins. Safe to align with production.
- [ ] **Turnstile captcha: do NOT enable blindly.** Supabase Auth
      captcha applies to password sign-in for every client,
      including the mobile app, unless the app sends a captcha
      token. Options: (a) leave captcha off in staging (website
      login still password + RLS protected; acceptable for a
      staging test), or (b) confirm the app sends captcha tokens,
      then enable with the same Turnstile secret Lester pastes in
      the dashboard (never in chat). Default: (a).
- [ ] Site URL + redirect allow-list: set to the staging website
      URL + `<staging-url>/accept-invite` once the Vercel staging
      deployment exists (§5). This does not affect mobile deep
      links unless the app uses Auth redirect URLs — confirm.
- [ ] Require-current-password: align with production decision
      (still OFF/unconfirmed there); leave OFF for the test unless
      Lester says otherwise.

## 4. Staff account provisioning (staging only)

Staging legacy `User` rows: 3 ACTIVE (ADMIN, DOCTOR,
STAFF_GROOMER). No Super Admin legacy row.

- [ ] Create Supabase Auth users for the 3 staff (invite links via
      `provision_profile(...)` + Auth admin generateLink, same
      pattern as production; links shared privately, passwords set
      by each person, never in chat).
- [ ] Link profiles to legacy ids (`legacy_user_id`) so
      appointments/audit keep pointing at the same staff identity;
      roles ADMIN / DOCTOR / STAFF_GROOMER, clinical vet/groomer.
- [ ] Super Admin in staging: Lester's call — provision
      `superadmin@example.com` profile (no legacy row needed) or
      skip for the announcement test. Exactly-one indexes enforce
      at most one Admin/Super Admin either way.
- [ ] Verify each staff login reaches the staging website and
      `can('announcements')` is true; customer login still has no
      staff access.

## 5. Staging website deployment

- [ ] Branch in `eironnn/Staff-Dashboard` (e.g.
      `staging/carepaws-connect`) from `feat/supabase-pure`.
      **Do not merge this branch into production**: it contains
      the staging-only RPC rename below.
- [ ] One-line change on that branch: `lib/supabase-write.ts`
      `generateReminders` descriptor name
      `generate_reminders` → `staff_generate_reminders`.
      (Production keeps the old name; merging would break prod
      reminders.)
- [ ] Vercel: separate staging project or preview deployment with
      env vars scoped to staging only:
      `CAREPAWS_BACKEND=supabase`,
      `NEXT_PUBLIC_SUPABASE_URL=https://ywwochqldfvkqupqanpd.supabase.co`,
      `NEXT_PUBLIC_SUPABASE_ANON_KEY=<staging anon key>`,
      `NEXT_PUBLIC_TURNSTILE_SITE_KEY=<existing site key>`
      (widget may render; Auth captcha stays off per §3a, so
      login must not hard-fail without a token — verify).
- [ ] Confirm production Vercel env/deployment untouched.

## 6. Invite-staff Edge Function (only if team invites are tested)

Not needed for the announcement proof. If wanted: deploy
`supabase/functions/invite-staff` from carepaws-dashboard to
staging with staging service-role secret in function env (never
in repo/chat), verify unauthenticated call returns 401 and
ADMIN/SUPER_ADMIN grants are refused.

## 7. Proof test (primary: announcement)

1. [ ] Staff signs in on the **staging website**.
2. [ ] Announcements → create draft: title/body, audience
       **App users** (APP_USERS; or All), channel In-app. Save.
3. [ ] Mobile app (owner account): refresh/re-open announcements
       — draft must **not** appear. (No realtime today; refresh
       is expected behavior unless optional migration 12 applied
       and the app subscribes.)
4. [ ] Staff clicks **Send** on the staging website.
5. [ ] Verify row in staging `Announcement`: status SENT,
       audience APP_USERS, channel IN_APP, sentAt set.
6. [ ] Mobile app refresh/re-open — announcement **appears**.
       Record whether it needed refresh (expected) or arrived
       live (only with realtime + subscription).
7. [ ] Staff **Undo send** → mobile refresh — announcement gone.
       (Sent announcements can't be deleted directly; undo first,
       then delete the draft if cleaning up.)
8. [ ] Secondary regression: owner books an appointment in the
       app → staff sees it on staging website → confirm →
       status updates in app. Also re-run §2 mobile checks.
9. [ ] Production sanity: production website login + bootstrap
       still fine; production counts unchanged.

## 8. Rollback

The staff layer is additive; the fastest rollback is to stop
using the staging website (mobile keeps working regardless).
Full removal, if ever needed, in reverse: drop staff RPCs/
bootstrap/profiles/permission_overrides/rpc_rate_limits, drop
staff `rls_select_*` policies (keep every customer policy),
delete seeded Branch row if unused. Enum values
(SUPER_ADMIN/AWAITING_PICKUP) and added columns can stay harmlessly;
Invoice.status can be cast back to text. Customer data, functions,
triggers, cron, and buckets are never touched by rollback.

## Approval needed from Lester

One tap: **apply migrations 00–11 to carepaws-staging** (plus
optional 12 realtime yes/no), provision the 3 staff accounts
(+ Super Admin yes/no), and deploy the staging website branch.
Captcha stays off in staging unless he confirms the mobile app
sends Turnstile tokens.

## Post-apply fix: Product.need normalization (migration 14)

Applied 2026-12-31 after Lester hit `Product_need_check` adding a
product on the staging website: staging constrains `Product.need`
to the mobile lowercase vocabulary, the website sends legacy
capitalized labels. Migration 14 adds a BEFORE INSERT/UPDATE
trigger mapping labels to lowercase (unknown -> 'all'), keeps the
mobile constraint, and maps back to the legacy label in
`_product_json`. Sibling staging-only CHECK constraints audited —
no other staff-RPC landmine (see migration header). Tests 90/90.
Note: staff-added products default `customerVisible=false`, so
they do not appear in the mobile shop (`customer_products` view)
until visibility is flipped — behavior unchanged, decision pending.

## Post-apply fix batch: migrations 15–18 (2026-12-31 late)

- 15 mobile→staff ClinicNotification triggers (booking/cancel/
  reschedule/reservation/chat+unread/feedback/triage; deduped,
  exception-safe, customers cannot forge) + staff-created
  appointment customer notification on creation.
- 16 medical release on create + backfill + customer `record`
  notifications; website-added products customerVisible=true.
- 17 send_due_announcements() + pg_cron every minute;
  expire_reservations cron every 5 minutes.
- 18 staff_heartbeat_me() for authenticated staff; directory from
  profiles. Website: invite-staff Edge Function deployed to
  staging + invite/resend/revoke/deactivate/reactivate wired to
  it + 60s presence heartbeat (staging branch only, never merge
  to production). Tests: PGlite 139/139, dashboard 444/444,
  invite-staff unit 19/19, throwaway invite E2E cleaned up.
