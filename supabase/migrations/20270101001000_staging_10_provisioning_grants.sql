-- CarePaws STAGING staff layer — LOCAL BUILD, NOT APPLIED.
-- Target: carepaws-staging ONLY (never production). Additive around the
-- live customer/mobile contract: no customer table/column/function/
-- policy is dropped or replaced. See docs/STAGING-DIFF.md and
-- docs/STAGING-APPLY-CHECKLIST.md in this repo.
-- Adapted from carepaws-dashboard/supabase/migrations/20261230060000_phase6_provisioning_grants.sql
-- No functional changes (service_role only).

-- CarePaws Phase 6: minimal service_role grants for provisioning.
--
-- Phase 2 revoked default table privileges, so the provisioning script
-- (scripts/provision-supabase-accounts.mjs, service_role via PostgREST)
-- could not read legacy "User" rows / existing profiles for preflight,
-- nor write its AuditEntry row (403). service_role is server-only
-- (never in the frontend); grant exactly what provisioning needs:
-- read legacy users + profiles, insert audit entries. No anon /
-- authenticated change; RLS unchanged.

grant select on table public."User" to service_role;
grant select on table public.profiles to service_role;
grant insert on table public."AuditEntry" to service_role;
-- PostgREST also needs schema usage (was revoked in Phase 2 hardening;
-- surfaced as 42501 "permission denied for schema public").
grant usage on schema public to service_role;
