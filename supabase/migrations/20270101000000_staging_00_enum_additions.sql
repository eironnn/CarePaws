-- CarePaws STAGING staff layer — LOCAL BUILD, NOT APPLIED.
-- Target: carepaws-staging ONLY (never production). Additive around the
-- live customer/mobile contract: no customer table/column/function/
-- policy is dropped or replaced. See docs/STAGING-DIFF.md and
-- docs/STAGING-APPLY-CHECKLIST.md in this repo.

-- Apply this file FIRST and on its own (not wrapped in a transaction
-- with later files): Postgres forbids using a newly added enum value
-- in the same transaction that adds it. IF NOT EXISTS makes it
-- idempotent. Existing values/order are untouched, so mobile reads
-- and writes keep working.
alter type public."AccessRole" add value if not exists 'SUPER_ADMIN';
alter type public."AnnouncementAudience" add value if not exists 'AWAITING_PICKUP';
