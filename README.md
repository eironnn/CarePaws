# CarePaws — Website ↔ Mobile Connection Test

Test project for connecting the CarePaws staff website to the pet-owner
mobile app through one shared backend.

## Current state

- Staff website: live in production on pure Supabase (Auth + RLS + RPCs),
  repo `eironnn/Staff-Dashboard`, branch `feat/supabase-pure`.
- Mobile app: Kotlin + Jetpack Compose scaffold on mock data
  (`USE_MOCK_DATA=true`), previously pushed to `eironnn/PetCare` under
  `mobile/`.
- Staging database: separate Supabase project `carepaws-staging`
  (Tokyo) already holds a customer/mobile backend — owner login
  (`Client.authUserId`), `book_appointment()`, `reserve_order()`,
  69 clients / 68 auth users. The staff website cannot run against
  it yet (no `profiles`, no `bootstrap()`/staff RPCs); adding that
  staff layer to staging is the connection test.
- This repo: the connection test. Same website project, staging
  database. Nothing here replaces production.

## Goal of the test

Prove one vertical slice end to end:

1. A pet owner signs in on mobile with their own account.
2. The app shows only that owner's pets and appointments.
3. The owner books an appointment in the app.
4. The booking appears on the staff website for clinic staff.

If that works, the same pattern extends to orders, triage, and
notifications.

## Rules

- Owners never get staff access. Owner identity is separate from staff
  profiles and linked to a `Client` record.
- The mobile app only ever holds the Supabase anon (publishable) key.
  Row Level Security is what protects the data. No service-role key,
  no database password, no secrets in this repo — it is public.
- Production website and database stay untouched until the test passes
  and Lester approves applying anything live.

See `docs/CONNECTION-PLAN.md` for the step-by-step plan.
