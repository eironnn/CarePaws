-- CarePaws STAGING staff layer — LOCAL BUILD, NOT APPLIED.
-- Target: carepaws-staging ONLY (never production). Additive around the
-- live customer/mobile contract: no customer table/column/function/
-- policy is dropped or replaced. See docs/STAGING-DIFF.md and
-- docs/STAGING-APPLY-CHECKLIST.md in this repo.

-- OPTIONAL, apply only if Lester wants live announcement push and
-- the mobile app subscribes (or will subscribe) to Announcement
-- changes. Verified 2026-12-31: Announcement is NOT in the
-- supabase_realtime publication (Appointment, CustomerNotification,
-- Order, Reminder, StaffPresence, ThreadMessage are), so today the
-- app sees new announcements on refresh/re-open, not instantly.
-- Adding the table is additive; RLS still gates every event
-- (announcement_customer_read), so drafts never leak to customers.
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime'
                       and schemaname = 'public'
                       and tablename = 'Announcement') then
    alter publication supabase_realtime add table public."Announcement";
  end if;
end $$;
