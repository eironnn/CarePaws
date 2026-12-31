# Staging Diff: production staff schema vs carepaws-staging

Date: 2026-12-31 (read-only inspection; nothing applied anywhere)
Projects: production `carepaws` (ref `lxhwaeehwvwwadsvfblg`) vs
staging `carepaws-staging` (ref `ywwochqldfvkqupqanpd`), both Tokyo.
Method: Supabase Management API `database/query` SELECTs only
(tables, columns, enums, policies, functions, triggers, constraints,
indexes, grants, row counts, auth config) on both projects.

## Headline

The mobile app is already connected to staging. Staging is a live
customer/mobile backend; production is the staff website backend.
They share most base tables but diverged. The staff layer can be
added to staging **additively** — no customer table, column,
function, policy, trigger, view, cron job, or data needs to be
dropped or replaced. Three collisions need explicit handling
(§Conflicts).

## Inventory

| | Production | Staging |
|---|---|---|
| Public tables | 47 | 51 (+4 customer views) |
| Columns | 458 | 477 |
| Enums | 36 | 23 |
| RLS policies | 44 (staff) | 39 (customer) |
| Public functions | 283 (staff RPCs) | 25 (customer) |
| Auth users | 18 | 68 |
| Clients / pets / appointments | 6 / 6 / 18 | 69 / 20 / 14 |
| Announcements | 4 | 1 (SENT, APP_USERS, sentAt null) |
| Realtime publication | none | Appointment, CustomerNotification, Order, Reminder, StaffPresence, ThreadMessage |
| Cron | demo-date refresh daily | `carepaws-generate-reminders` hourly |
| Storage buckets | none | offer-images, pet-documents, pet-photos, product-images, profile-photos |

Staging customer contract (must not break): `Client.authUserId` /
`customerId` (68 of 69 clients linked), `current_client_id()`,
`owns_pet()`, `book_appointment()`, `cancel_appointment()`,
`reschedule_appointment(p_appointment_id, p_new_start timestamp)`,
`reserve_order()`, `notify_customer()`, reminder sync/notify
triggers, customer views (`customer_products`,
`customer_clinic_settings`, `customer_staff_directory`,
`customer_app_release`), owner RLS policies, column-level grants
for direct mobile writes (Client/Pet/Reminder/Thread/…), and the
hourly customer `generate_reminders()` cron.

## Announcement path (Lester's primary test)

- Mobile reads `Announcement` **directly**. Policy
  `announcement_customer_read`: SELECT for `authenticated` where
  `status='SENT'` and `audience in ('ALL','APP_USERS')`.
- No triggers on Announcement, no CustomerNotification fan-out.
- Announcement is **not** in the realtime publication, so the app
  sees new announcements on refresh/re-open, not instantly
  (optional migration 12 adds it; only useful if the app
  subscribes).
- Website RPCs: `save_announcement_draft` writes DRAFT + audience
  + channel; `send_announcement` flips to SENT, stamps `sentAt`
  and `audienceCount`; `undo_send_announcement` back to DRAFT;
  `delete_announcement` refuses SENT rows (undo first).
- Staging Announcement lacks production's `channel` column and
  defaults — added by migration 01.
- The staff policy `rls_select_announcement`
  (`current_role() is not null`) must sit **alongside**
  `announcement_customer_read`; permissive policies OR together.
  Replacing the customer policy would break the primary test.

## Missing in staging (added by the migration set)

- Tables: `profiles`, `permission_overrides`, `rpc_rate_limits`,
  `supabase_pure_migrations`, `PromoCode`, `PromoRedemption`.
- Enums: `AnnouncementChannel`, `Appearance`, `InvoiceStatus`,
  `LeaveKind`, `LeaveStatus`, `NotificationKind`,
  `PromoDiscountType`, `PurchaseOrderStatus`, `ReminderScope`,
  `TemplateChannel`, plus staff `access_role` / `clinical_role` /
  `profile_status`. Enum values: `AccessRole.SUPER_ADMIN`,
  `AnnouncementAudience.AWAITING_PICKUP`.
- Columns on shared tables (all additive; NOT-NULL-without-default
  ones sit on empty stub tables, verified 0 rows): Announcement
  `channel`; Appointment `discountCentavos/noShowAt/notes/
  promoCode`; Order `clientName/discountCentavos/paidAt/promoCode/
  totalCentavos`; Invoice `spendCountedAt`; Reminder `dedupeKey`;
  Service `role` (backfilled from `staffRole`/`kind`, kept
  nullable); User `appearance/inviteExpiresAt/inviteTokenHash`;
  WaitingEntry `visitCountedAt`; and the full column sets of the
  id-only stubs AuditEntry, ClinicNotification, DayClose,
  LeaveRequest, MessageTemplate, ProductBatch, PurchaseOrder,
  PurchaseOrderLine, RefreshToken, Refund, StaffAvailability,
  Supplier, WaitlistEntry.
- Production column defaults staging lacks (createdAt, status
  defaults, etc.). Staging-specific defaults kept (Reminder
  Manila timestamps, Service id/createdAt, Pet petCode).
- Foreign keys (stub tables + SupplierProduct PK; ThreadMessage
  pet orphans verified 0) and ~70 production indexes.
- `bootstrap()` + 122 staff write RPCs + provisioning/rate-limit
  functions (production migrations, adapted — see checklist).
- Branch rows: staging has 0; migration 01 seeds one from the
  existing ClinicSettings row when Branch is empty.

## Staging-only (kept untouched)

Tables AccountStatusEvent, AiKnowledgeEntry, AiReplyClaim,
AiTriageAttempt, AppRelease, CustomerNotification, HelpEntry,
IdLoginAttempt, Offer, StaffPresence; the 4 customer views;
extra columns (Client auth/language/prefs, Pet photo/archive,
Product customerVisible/species/…, Service kind/staffRole/…,
Thread kind, ThreadMessage authorClientId, Reminder
params/dueAtTs/dismissedAt, ClinicSettings booking* columns, …);
extra enum values ChatAuthor.CUSTOMER, ReminderStatus.DISMISSED,
ReminderType.CUSTOM; all customer policies/grants/triggers/cron/
buckets/data.

## Conflicts and how the build resolves them

1. **`generate_reminders()` name collision.** Staging's is the
   customer reminder generator (hourly pg_cron, service_role
   only); production's is a staff RPC. Replacing it would break
   mobile reminders. Resolution: staff RPC renamed
   `staff_generate_reminders()` (incl. rate-limit wrapper); the
   staging website needs a one-line change in
   `lib/supabase-write.ts` (`generateReminders` descriptor name).
2. **`reschedule_appointment` overload.** Mobile:
   `(p_appointment_id text, p_new_start timestamp)`; staff:
   `(p_id text, p_new_start timestamptz)`. Distinct argument
   names/types — Postgres overloads them and PostgREST routes by
   argument name. Mobile function untouched; verified locally.
3. **`Order.method` type.** Staging: `PaymentMethod` enum
   (CASH/CARD/GCASH, 1 row = CASH) — the mobile contract.
   Production: title-case text ('Cash'). Resolution: keep the
   enum; adapted staff RPCs write enum labels and map back to
   Cash/Card/GCash in `_order_json` and bootstrap JSON, so the
   website contract is unchanged.
4. **`Invoice.status` type.** Staging text (0 rows), production
   `InvoiceStatus` enum. Resolution: guarded conversion to the
   enum in migration 01 — aborts if any value falls outside
   PAID/UNPAID/OVERDUE. JSON output identical, mobile reads
   unaffected.
5. **Phase-2 revokes would kill mobile grants.** Production's RLS
   migration revokes all table privileges from `authenticated`
   then grants SELECT. In staging that would delete mobile
   column-level write grants and the Reminder DELETE grant.
   Resolution: adapted migration 03 removes every such revoke;
   staff SELECT policies are added alongside customer policies.
6. **ClinicSettings id.** Staging row id is `settings` (mobile
   view reads it); production RPCs hardcode `current`.
   Resolution: adapted bootstrap/settings RPCs use `settings`;
   single row, no split-brain, mobile untouched.
7. **Service shape.** Staging services use `kind`/`grooming`/
   `staffRole` (2 rows: svc-check, svc-groom); website uses
   `role`. Resolution: add nullable `role`, backfill
   VET/GROOMER; adapted create/update_service maintain
   kind/grooming/staffRole from role so website-created services
   show correctly in the app. `kind` gets a CLINICAL default.
8. **Auth config drift.** Staging: sign-ups disabled (good —
   mobile accounts already exist), password min 6, no captcha,
   site_url localhost, OTP 8 digits. Production: sign-ups off,
   password min 12 + character classes, Turnstile captcha on.
   Staging website login needs the production-style settings
   **without** breaking mobile login — see checklist (captcha is
   the risky one: enabling Turnstile on Auth affects every
   password sign-in, including mobile, unless the app sends a
   captcha token).

## Known cosmetic/secondary drift (documented, not "fixed")

- ReminderStatus.DISMISSED rows read as "pending" in the website
  mapper; ReminderType.CUSTOM as "custom".
- Pet.weightKg is nullable in staging (17 of 20 null) vs NOT NULL
  in production; kept nullable.
- Service createdAt/updatedAt are timestamptz in staging vs naive
  timestamp in production; JSON renders with offset, mapper
  parses fine.
- Staff `User` rows in staging: 3 ACTIVE (ADMIN, DOCTOR,
  STAFF_GROOMER), no Super Admin legacy row. Staff profiles are
  provisioned against these legacy ids at apply time.
- Production demo-date refresh migration is **excluded**: staging
  data is real mobile/test data, not the demo seed.

## Local proof

`supabase/tests/staging-staff-layer.test.mjs` (PGlite): staging-
shaped fixture (real enums/tables/policies/views from this diff;
customer function bodies stubbed to signatures) + migrations
00–11 + optional 12 → **56 passed, 0 failed**, including the
primary announcement flow (draft invisible → send APP_USERS →
customer session sees it → undo hides it → delete), customer
contract preservation, bootstrap on staging shape, Order.method
enum write/JSON mapping, renamed staff reminders, and base-gap
re-apply idempotency. Not proven locally: real Supabase Auth,
PostgREST routing, Edge Function, Vercel deploy, the actual
mobile app binary, and production-scale data volumes.
