# Connectivity Audit — CarePaws staging (website ↔ database ↔ mobile)

Date: 2026-12-31 ~22:45–22:50 +08. Read-only audit (SELECTs + code
inspection; nothing changed). Staging was live during the audit —
Lester sent a 3rd announcement ("Clinic hours update") and a 2nd
order appeared mid-check, so counts are as of ~22:48 +08.

Scope: staff website code (`carepaws-dashboard`, staging branch =
production code + 1 RPC rename), staging database
`carepaws-staging`, and the mobile/customer database contract.
The mobile app binary/code is not in this workspace: app-side
rendering is marked **Unverified** where it matters.

## Snapshot

- 57 public tables (RLS on all) + 4 customer views, 83 policies
  (~43 staff / 39 customer), 310 functions (128 staff RPCs,
  11 customer RPCs), 10 triggers, 1 cron job, 7 realtime tables,
  5 storage buckets, 5 Edge Functions (ai-triage, carepaws-ai,
  issue-credential, disable-account, id-login; **no invite-staff**).
- Migrations 00–13 all applied. Website: 125 RPC descriptors →
  122 RPCs + bootstrap + activate_my_profile; 34 bootstrap
  collections; 33 routes / 19 nav items; no silent NestJS fallback
  under `CAREPAWS_BACKEND=supabase`.
- Data: 69 clients (68 app-linked, 17 disabled → 52 deliverable),
  20 pets, 14 appointments (all mobile-booked), 2 orders,
  3 announcements (all SENT/IN_APP), 196 customer notifications
  (156 announcement = 3 × 52), 7 threads / 23 messages,
  0 triage cases, 4 staff profiles ACTIVE, 72 auth users.
- 26 tables empty (mostly staff features with no staging data yet:
  invoices, promos, purchase orders, suppliers, leave, templates,
  batches, recurring, waitlist, feedback, triage…).

## Matrix

Verdicts: **Connected** = works end to end across the surfaces it
should span. **Partial** = works on one surface / with a missing
link. **Not connected** = broken or absent. **Unverified** =
database side ready, app rendering unknown.

| # | Feature | Verdict | Evidence / gap |
|---|---|---|---|
| 1 | Staff login, profiles, roles | Connected | 4 ACTIVE profiles, capability-gated bootstrap/RPCs, login verified live by Lester |
| 2 | Staff invite from website | **Not connected** | UI mints legacy token RPCs only; never calls invite-staff Edge Function (not deployed in staging either); accept-invite expects Auth token_hash → new invites unredeemable. Deactivate also RPC-only (no Auth ban; profile gate still blocks login) |
| 3 | Customer login | Connected | 68/69 clients auth-linked, `id-login` Edge Function (public entry), 68 auth users have signed in |
| 4 | New customer registration | Partial | Sign-ups disabled; `issue-credential` Edge Function exists (presumed provisioning path, flow unverified); no DB auth trigger; staff-registered walk-ins get no authUserId/customerId and can't log in until linked |
| 5 | Appointments (staff) | Connected | 24 RPCs: create/confirm/decline/reschedule/no-show/check-in/queue; staging data visible via bootstrap |
| 6 | Booking (mobile) | Connected | `book_appointment` with hours/horizon/capacity/idempotency; all 14 staging appointments mobile-booked |
| 7 | Appointment cross-surface | Partial | Rows visible both ways; staff status changes notify customer (trigger); but mobile booking/cancel/reschedule creates **no staff ClinicNotification**, reschedules notify nobody, staff-created appointments notify only on first status change |
| 8 | Waitlist / recurring / no-show | Partial | Staff RPCs complete; tables empty in staging; customer read-only on recurring/waiting; waitlist "notify" is a recorded flag, no SMS |
| 9 | Pets (profile) | Connected | Shared Pet table; customer own-pet CRUD + archive; staff see edits via bootstrap |
| 10 | Medical records | Partial | Vaccinations/allergy/weight/prescription customer-visible immediately; visit notes/labs/timeline need `releasedAt` — **no staff function sets it**, so staff-created notes/labs are invisible to customers and send no `record` notification |
| 11 | Pet photo | Partial | Mobile `set_pet_photo` + private buckets work (6 objects); staff side display-only, no upload, no approval flow (`pendingPhotoPath` unconsumed) |
| 12 | Clients | Partial | Staff register/edit + customer self-edit (name/phone/language/reminderPrefs/photo) share the table; staff registration doesn't create app identity (see #4) |
| 13 | Triage (staff) | Partial | Queue/verdict/override/escalate RPCs + UI complete; 0 cases in staging; outcomes create no customer notification |
| 14 | Triage (mobile submission) | Partial / Unverified | Customer DB access is SELECT-only; `ai-triage` Edge Function exists (service-role write path presumed); AiKnowledgeEntry 6 rows, AiTriageAttempt 0 |
| 15 | AI chat | Partial | `carepaws-ai` Edge Function + AiReplyClaim (9) + AI messages (11) + customer notification trigger; no staff-website counterpart for AI knowledge/claims |
| 16 | Inbox (staff ↔ customer) | Partial | Shared threads/messages, staff replies notify customer, realtime on messages; customer messages set **no unread flag and no staff bell** |
| 17 | Products & services catalog | Connected | `customer_products` view (2/3 visible), services active 2/2 with kind/grooming/staffRole sync; staff CRUD wired |
| 18 | Orders / reservations | Partial | `reserve_order` (stock, restricted-prescription, pickup code, idempotent) + staff advance/payment/pickup, status notifications both ways on update; gaps: no staff bell on new reservation, `expire_reservations` unscheduled (no cron), order `totalCentavos` not set by mobile path |
| 19 | Billing / invoices | Partial | Staff invoice/day-close RPCs + customer own-invoice read; 0 invoices in staging (untested with real data) |
| 20 | Promos | Partial | Redemption inside appointment/order payloads (server-computed); no promo CRUD UI/RPC, 0 promo codes in staging, mobile has no promo path |
| 21 | Inventory / suppliers / purchase orders | Connected (staff-only) | Full RPC set; tables empty in staging; correctly no customer access |
| 22 | Announcements | Connected | Staff send → customer read policy + realtime + notification fan-out (52/announcement, 3 announcements proven live); undo/delete retract |
| 23 | Announcement scheduling | Partial | Schedule flips status only; **no due-sender cron/trigger** — scheduled announcements never auto-send |
| 24 | SMS / email / push delivery | **Not connected** | Channels recorded only (honest UI copy); no provider; non-IN_APP sends create no customer notification |
| 25 | Reminders | Connected | Customer cron hourly (123 runs, all succeeded), sync triggers, dismiss rules; staff "send" notification lands at next hourly cron |
| 26 | Customer notifications | Connected / Unverified | Kinds appointment/reservation/chat/reminder/record/announcement, realtime, own-only RLS, mark-read; app rendering of `announcement`/`record` kinds unverified |
| 27 | Clinic (staff) notifications | Partial | Staff-action events only (2 announcement rows); **mobile-originated events are silent** (booking, reservation, chat, feedback) |
| 28 | Message templates | Partial | Stored text CRUD only; nothing sends them |
| 29 | Clinic settings & branches | Connected | Shared settings; customer view exposes hours/horizon/windows; booking RPC enforces them; 1 branch seeded |
| 30 | Leave & staff availability | Partial | Staff RPCs/UI complete, tables empty; mobile availability = busy-slot RPC (no capacity/hours in the RPC itself) |
| 31 | Staff presence & directory | Partial | Directory view = legacy User rows only (2 shown, profiles not reflected); `staff_heartbeat` is service-role-only → website can't heartbeat, presence empty, `clinic_online()` false |
| 32 | Feedback | Partial | Customer insert + staff read via bootstrap; 0 rows; no reply/ack/notification |
| 33 | Help / offers / app release | Partial | Customer read-only content; no staff management UI (service-role/manual); AppRelease exists but disabled → no update prompt |
| 34 | Audit log & analytics | Connected (staff) | AuditEntry writing (5 rows), analytics derived from bootstrap; read-only by design |
| 35 | Realtime | Partial | 7 tables: Announcement, Appointment, CustomerNotification, Order, Reminder, StaffPresence, ThreadMessage. Not realtime: Pet, Thread, Product/Service, ClinicNotification |
| 36 | Storage | Partial | 5 buckets, owner-folder policies for pet/profile photos+documents, public offer/product images; no staff storage policies, no size/MIME limits, product photo upload UI disabled |

**Totals: 12 Connected, 22 Partial, 2 Not connected** (of 36;
several Connected rows carry an app-rendering Unverified note).

## Urgent / broken

1. **Staff invites from the website are broken** (#2) — anyone
   invited via Team access cannot redeem. Fix: deploy invite-staff
   Edge Function to staging + wire frontend invite/resend/revoke/
   deactivate to it (same gap exists in production code).
2. **Scheduled announcements never send** (#23) — no due-sender.
3. **Staff medical notes invisible to customers** (#10) —
   `releasedAt` never set by staff RPCs.

## Prioritized gaps (demo impact order)

1. Mobile→staff ClinicNotification fan-out (booking, reservation,
   chat, feedback) + thread unread flag — staff currently blind
   to mobile activity until they open the screen.
2. Invite flow fix (#2 above).
3. Medical release wiring: set `releasedAt` on staff create (or a
   release action) + record notification for labs/timeline.
4. Scheduled-announcement sender cron.
5. Customer provisioning/link path: staff register → app account
   (or document issue-credential flow); confirm registration UX
   with sign-ups disabled.
6. `expire_reservations` cron; staff heartbeat callable by website
   (presence/directory from profiles).
7. Verify app rendering: announcement/record notification kinds,
   realtime subscriptions, `/announcements` route.
8. Data seeding for empty staff features (invoices, promos,
   suppliers/POs, leave, templates, batches) so staging demos
   don't show empty screens; audienceCount 69 vs 52 delivered
   display mismatch.
9. Hardening: staging password policy min 6 (staff share it),
   bucket size/MIME limits, stray anon REFERENCES/TRUNCATE grants
   on promo tables, customer reschedule clinic-hours check.
10. SMS/email/push provider + product photo upload (known
    recorded-only features; needs Lester's provider choice).

## Confirmed known gaps

SMS/email/push: not delivered. Product photo upload: absent.
invite-staff in staging: not deployed. Mobile registration:
sign-ups disabled, edge-function dependent. Announcement kind
rendering in app: unverified (rows + realtime ready).

## Fix batch applied 2026-12-31 late (Lester: "do it, fix it now")

Migrations 15–18 applied to carepaws-staging, tests 139/139,
staging website redeployed (branch staging/carepaws-connect).
Verdict changes:

- #2 Staff invite: **Connected (staging)** — invite-staff Edge
  Function deployed to staging (verify_jwt on, redirect/CORS
  secrets set), website invite/resend/revoke/deactivate/reactivate
  wired to it; throwaway invitee end-to-end (invite → accept link →
  set password → activate → profile ACTIVE), then cleaned up.
  Production code still has the old wiring — port needs Lester's
  approval (function already deployed in production).
- #7 Appointment cross-surface: **Connected** — mobile
  booking/cancel/reschedule create staff bell rows; staff-created
  appointments notify the customer on creation.
- #10 Medical records: **Connected** — releasedAt stamped on
  create (visit notes/labs/timeline), existing rows backfilled,
  customer `record` notification on release.
- #16 Inbox: **Connected** — customer message sets thread unread +
  staff bell.
- #18 Orders: reservation bell + expire_reservations cron
  (*/5) added; totalCentavos gap remains.
- #23 Announcement scheduling: **Connected** — send_due_announcements
  cron every minute (Asia/Manila wall-time semantics), fan-out +
  undo verified.
- #27 Clinic notifications: **Connected** for mobile-originated
  booking/cancel/reschedule/reservation/chat/feedback/triage.
- #31 Presence/directory: **Connected** — staff_heartbeat_me()
  callable by authenticated staff (website heartbeats every 60s),
  directory sourced from ACTIVE DOCTOR/STAFF_GROOMER profiles.
- #32 Feedback: staff bell added (reply/ack still absent).
- Product visibility (Lester's tapped option): website-added
  products now customerVisible=true by default and appear in
  customer_products; pre-existing hidden products untouched
  (his "Lester" product had not been re-added yet at fix time).
  Staging-only: production has no customerVisible column.

Still partial/not connected: #4 registration provisioning, #8
waitlist SMS, #11 pet photo approval, #13/#14 triage outcomes/AI,
#15 AI knowledge UI, #19 invoices untested with data, #20 promos,
#24 SMS/email/push delivery, #28 templates sending, #33 help/
offers/app-release management, #35 realtime coverage, #36 storage
limits. App-side rendering of announcement/record kinds remains
unverified.
