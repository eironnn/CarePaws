-- Migration 16 (staging): medical release + website products visible
-- in the mobile shop by default.
--
-- Audit #10: visit notes / labs / timeline entries are customer-
-- readable only when releasedAt is set, but no staff function set it
-- (vaccinations/allergies/weights/prescriptions are visible
-- immediately). There is no deliberate release action in the UI, so
-- release happens on create, matching the other record types.
-- Backfill first (before the notify triggers exist, so old rows do
-- not spam customer notifications), then BEFORE INSERT stamps
-- releasedAt and AFTER INSERT/UPDATE fans out the customer `record`
-- notification (extending the existing trg_notify_record pattern,
-- which only covered VisitNote UPDATE).
--
-- Lester 2026-12-31: "Make website-added products visible in mobile
-- shop by default" — add_product inserts get customerVisible=true
-- (trigger keyed on a staff actor, so mobile/service inserts keep
-- their explicit visibility). Pre-existing hidden products are NOT
-- flipped. Production has no customerVisible column: staging-only.

-- Backfill: existing staff rows become customer-visible silently.
update public."VisitNote"
   set "releasedAt" = coalesce("createdAt" at time zone 'utc', now())
 where "releasedAt" is null;
update public."LabResult"
   set "releasedAt" = coalesce("createdAt" at time zone 'utc', now())
 where "releasedAt" is null;
update public."TimelineEntry"
   set "releasedAt" = coalesce("createdAt" at time zone 'utc', now())
 where "releasedAt" is null;

create or replace function public._trg_release_on_create()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if new."releasedAt" is null then
    new."releasedAt" := now();
  end if;
  return new;
end $$;
revoke all on function public._trg_release_on_create()
  from public, anon, authenticated;

drop trigger if exists visitnote_release_on_create
  on public."VisitNote";
create trigger visitnote_release_on_create
  before insert on public."VisitNote"
  for each row execute function public._trg_release_on_create();
drop trigger if exists labresult_release_on_create
  on public."LabResult";
create trigger labresult_release_on_create
  before insert on public."LabResult"
  for each row execute function public._trg_release_on_create();
drop trigger if exists timeline_release_on_create
  on public."TimelineEntry";
create trigger timeline_release_on_create
  before insert on public."TimelineEntry"
  for each row execute function public._trg_release_on_create();

-- Customer `record` notification on release (insert or later update
-- that first sets releasedAt). Redefines the mobile trg_notify_record
-- to cover all three tables; the existing VisitNote UPDATE trigger
-- (notify_record) keeps working, dedupe via sourceRef.
create or replace function public.trg_notify_record()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_client text;
  v_kind text := case tg_table_name
                   when 'VisitNote' then 'visitNoteId'
                   when 'LabResult' then 'labResultId'
                   else 'timelineEntryId' end;
  v_ref text := case tg_table_name
                  when 'VisitNote' then 'visitnote:'
                  when 'LabResult' then 'labresult:'
                  else 'timeline:' end;
begin
  begin
    if new."releasedAt" is not null
       and (tg_op = 'INSERT' or old."releasedAt" is null) then
      select "ownerId" into v_client from public."Pet"
       where id = new."petId";
      if v_client is not null then
        perform public.notify_customer(v_client, 'record',
          jsonb_build_object(v_kind, new.id, 'petId', new."petId"),
          '/pets/' || new."petId" || '/records',
          v_ref || new.id);
      end if;
    end if;
  exception when others then
    raise warning 'record notify failed: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function public.trg_notify_record()
  from public, anon, authenticated;

drop trigger if exists visitnote_record_notify on public."VisitNote";
create trigger visitnote_record_notify
  after insert on public."VisitNote"
  for each row execute function public.trg_notify_record();
drop trigger if exists labresult_record_notify on public."LabResult";
create trigger labresult_record_notify
  after insert or update on public."LabResult"
  for each row execute function public.trg_notify_record();
drop trigger if exists timeline_record_notify
  on public."TimelineEntry";
create trigger timeline_record_notify
  after insert or update on public."TimelineEntry"
  for each row execute function public.trg_notify_record();
-- (existing notify_record AFTER UPDATE trigger on VisitNote remains)

-- Website-added products visible in the mobile shop by default.
create or replace function public._trg_product_website_visible()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if public._is_staff_actor() then
    new."customerVisible" := true;
  end if;
  return new;
end $$;
revoke all on function public._trg_product_website_visible()
  from public, anon, authenticated;
drop trigger if exists product_website_visible on public."Product";
create trigger product_website_visible
  before insert on public."Product"
  for each row execute function public._trg_product_website_visible();
