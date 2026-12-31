-- CarePaws STAGING — announcement -> mobile notification fan-out.
-- Target: carepaws-staging ONLY (never production). Additive around the
-- live customer/mobile contract.
--
-- Why: a SENT announcement is readable by the mobile app
-- (announcement_customer_read), but nothing created a
-- CustomerNotification, so it never appeared in the app's notification
-- list. Verified 2026-12-31: no trigger on Announcement,
-- send_announcement() writes no CustomerNotification, and
-- CustomerNotification.kind already allows 'announcement' in staging
-- (check constraint includes it) and the table is already in the
-- supabase_realtime publication.
--
-- Design:
-- * Trigger on Announcement (any send path works, staff RPCs untouched).
-- * SENT + channel IN_APP -> one CustomerNotification per recipient:
--     kind      = 'announcement'
--     route     = '/announcements'
--     sourceRef = 'announcement:<announcementId>:<clientId>'
--       (per-client because CustomerNotification.sourceRef is globally
--        UNIQUE in staging; the unique index is the dedupe guard)
--     params    = {announcementId, title, body, audience, label}
--       (label mirrors the reminder params shape for generic renderers)
-- * Recipients are deliverable clients only: authUserId present and
--   disabledAt null (current_client_id() excludes disabled accounts, so
--   rows for them could never be read). ALL and APP_USERS therefore
--   resolve to the same deliverable set today; note this intentionally
--   differs from _audience_count(), whose APP_USERS counts owners with
--   upcoming appointments — notification delivery follows app accounts.
-- * AWAITING_PICKUP mirrors _audience_count(): distinct clients with a
--   READY_FOR_PICKUP order, intersected with deliverable clients.
-- * Undo (SENT -> DRAFT), unschedule, channel change away from IN_APP,
--   or delete removes the fan-out rows. Draft/scheduled create nothing.
-- * Re-send / re-trigger is idempotent via the sourceRef unique index;
--   title/body edits while SENT refresh params but preserve readAt.
-- * The trigger never breaks the send transaction: fan-out errors are
--   caught and raised as warnings. The backfill below calls the sync
--   function directly, so its errors stay visible at apply time.
-- * Backfill: existing SENT IN_APP announcements get their rows through
--   the same dedupe path.

-- Kind check must allow 'announcement' (already true in staging; this
-- keeps the migration correct on a shape where it is not yet).
do $$ begin
  if exists (
    select 1 from pg_constraint
     where conrelid = 'public."CustomerNotification"'::regclass
       and conname = 'CustomerNotification_kind_check'
       and pg_get_constraintdef(oid) not like '%announcement%'
  ) then
    alter table public."CustomerNotification"
      drop constraint "CustomerNotification_kind_check";
    alter table public."CustomerNotification"
      add constraint "CustomerNotification_kind_check"
      check (kind = any (array['appointment','reservation','chat',
                                'reminder','record','announcement']));
  end if;
end $$;

-- Dedupe guard (already present in staging).
create unique index if not exists "CustomerNotification_sourceRef_key"
  on public."CustomerNotification" ("sourceRef");

create or replace function public._announcement_recipients(p_audience text)
returns setof text
language sql stable security definer
set search_path = public, pg_temp
as $$
  select c.id
    from public."Client" c
   where c."authUserId" is not null
     and c."disabledAt" is null
     and (
       coalesce(p_audience, 'ALL') in ('ALL', 'APP_USERS')
       or (
         p_audience = 'AWAITING_PICKUP'
         and exists (
           select 1 from public."Order" o
            where o."clientId" = c.id
              and o.status::text = 'READY_FOR_PICKUP'
         )
       )
     )
$$;
revoke all on function public._announcement_recipients(text)
  from public, anon, authenticated;

create or replace function public._announcement_notification_sync(
  p_id text, p_title text, p_body text, p_audience text,
  p_status text, p_channel text)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_prefix text := 'announcement:' || p_id || ':';
begin
  if p_id is null then
    return;
  end if;

  if coalesce(p_status, '') <> 'SENT'
     or coalesce(p_channel, 'IN_APP') <> 'IN_APP' then
    delete from public."CustomerNotification"
     where kind = 'announcement'
       and starts_with("sourceRef", v_prefix);
    return;
  end if;

  -- Drop rows for clients no longer in the audience.
  delete from public."CustomerNotification" n
   where n.kind = 'announcement'
     and starts_with(n."sourceRef", v_prefix)
     and n."clientId" not in (
       select r from public._announcement_recipients(p_audience) r
     );

  insert into public."CustomerNotification"
    ("clientId", kind, params, route, "sourceRef")
  select r,
         'announcement',
         jsonb_build_object(
           'announcementId', p_id,
           'title', coalesce(p_title, ''),
           'body', coalesce(p_body, ''),
           'audience', coalesce(p_audience, 'ALL'),
           'label', coalesce(p_title, '')),
         '/announcements',
         v_prefix || r
    from public._announcement_recipients(p_audience) r
  on conflict ("sourceRef") do update
     set params = excluded.params,
         route = excluded.route;
end $$;
revoke all on function public._announcement_notification_sync(
  text, text, text, text, text, text)
  from public, anon, authenticated;

create or replace function public._announcement_notification_trigger()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  begin
    if tg_op = 'DELETE' then
      delete from public."CustomerNotification"
       where kind = 'announcement'
         and starts_with("sourceRef", 'announcement:' || old.id || ':');
      return old;
    end if;
    perform public._announcement_notification_sync(
      new.id, new.title, new.body, new.audience::text,
      new.status::text, new.channel::text);
  exception when others then
    -- Fan-out must never break sending/undoing/deleting an announcement.
    raise warning 'announcement notification fan-out failed for %: %',
      coalesce(new.id, old.id), sqlerrm;
  end;
  return new;
end $$;
revoke all on function public._announcement_notification_trigger()
  from public, anon, authenticated;

drop trigger if exists announcement_notification_fanout
  on public."Announcement";
create trigger announcement_notification_fanout
  after insert or update or delete on public."Announcement"
  for each row
  execute function public._announcement_notification_trigger();

-- Realtime: CustomerNotification is already published in staging;
-- guarded so this stays a no-op there and correct elsewhere.
do $$ begin
  if exists (select 1 from pg_publication
              where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime'
                        and schemaname = 'public'
                        and tablename = 'CustomerNotification') then
    alter publication supabase_realtime
      add table public."CustomerNotification";
  end if;
end $$;

-- Backfill existing SENT IN_APP announcements (same dedupe path).
do $$
declare a record;
begin
  for a in
    select id, title, body, audience::text as audience,
           status::text as status, channel::text as channel
      from public."Announcement"
     where status::text = 'SENT'
       and coalesce(channel::text, 'IN_APP') = 'IN_APP'
  loop
    perform public._announcement_notification_sync(
      a.id, a.title, a.body, a.audience, a.status, a.channel);
  end loop;
end $$;
