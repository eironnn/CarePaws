-- CarePaws STAGING staff layer — LOCAL BUILD, NOT APPLIED.
-- Target: carepaws-staging ONLY (never production). Additive around the
-- live customer/mobile contract: no customer table/column/function/
-- policy is dropped or replaced. See docs/STAGING-DIFF.md and
-- docs/STAGING-APPLY-CHECKLIST.md in this repo.
-- Adapted from carepaws-dashboard/supabase/migrations/20261230070000_phase6_authenticated_schema_usage.sql
-- Staging public schema already grants USAGE to anon/authenticated/
-- service_role (mobile depends on it); this grant is a no-op safety
-- net. Anon usage is deliberately NOT revoked.

-- Phase 6 fix: authenticated needs USAGE on schema public.
--
-- Root cause of the preview accept-invite failure (2026-12-30):
-- verify + set-password succeeded, then activate_my_profile() and the
-- profiles read failed with 42501 "permission denied for schema
-- public". The live public schema ACL only had postgres + service_role
-- (Phase 6 provisioning grants), so every PostgREST call as
-- `authenticated` — RPCs and RLS-guarded selects alike — was denied
-- before RLS/grants were even evaluated. PGlite harnesses passed
-- because a fresh Postgres grants USAGE on public to PUBLIC.
--
-- USAGE only lets the role resolve objects in the schema; table
-- grants, function EXECUTE grants and RLS policies still decide
-- everything. anon deliberately gets nothing (denied at the schema).
begin;
grant usage on schema public to authenticated;
commit;
