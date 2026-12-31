-- Migration 15 (staging): mobile-originated events reach the staff
-- bell. Audit 2026-12-31 gap #1/#7/#16/#18/#27/#32: customer booking,
-- cancel/reschedule, reservation, chat message, feedback and triage
-- submission created no ClinicNotification (and chat set no unread
-- flag), so staff were blind to mobile activity. Also: staff-created
-- appointments now notify the customer on creation, not only on the
-- first status change (audit #7).
--
-- Design: AFTER triggers only; every fan-out is exception-safe (a
-- notification failure must never break the customer action) and
-- deduped on ClinicNotification."dedupeKey" (unique index exists).
-- "Mobile-originated" = the acting auth user has no ACTIVE staff
-- profile (covers customer sessions and service-role Edge Functions
-- like ai-triage; staff RPC actions keep their existing notifies).
-- ClinicNotification has no INSERT grant/policy for authenticated,
-- and the helper below is revoked from everyone: customers cannot
-- forge staff notifications.

create or replace function public._is_staff_actor()
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles p
     where p.id = auth.uid() and p.status = 'ACTIVE')
$$;
revoke all on function public._is_staff_actor()
  from public, anon, authenticated;

-- Insert one staff-bell row, honoring the ClinicSettings gates the
-- website already exposes (bookingRequests / triageAlerts). Settings
-- id is 'settings' in staging ('current' in production); accept both.
create or replace function public._clinic_notify_mobile(
  p_kind text, p_title text, p_body text, p_href text,
  p_urgent boolean, p_event text, p_dedupe text, p_source text,
  p_recipient_role text default null, p_gate text default null)
returns void language plpgsql security definer
set search_path = public, pg_temp
as $$
declare gated_off boolean := false;
begin
  if p_gate is not null then
    select case p_gate
             when 'bookingRequests' then not s."notifBookingRequests"
             when 'triageAlerts'    then not s."notifTriageAlerts"
             else false end
      into gated_off
      from public."ClinicSettings" s
     where s.id in ('settings', 'current')
     order by (s.id = 'settings') desc
     limit 1;
    if coalesce(gated_off, false) then return; end if;
  end if;
  insert into public."ClinicNotification"
    (id, kind, title, body, at, read, href, urgent,
     "recipientRole", "sourceRef", event, "dedupeKey", "createdAt")
  values
    (public._new_id(), p_kind::public."NotificationKind", p_title,
     p_body, public._now_utc(), false, p_href, p_urgent,
     p_recipient_role::public."AccessRole", p_source, p_event,
     p_dedupe, public._now_utc())
  on conflict ("dedupeKey") do nothing;
exception when others then
  raise warning 'clinic_notify_mobile % failed: %', p_event, sqlerrm;
end $$;
revoke all on function public._clinic_notify_mobile(
  text, text, text, text, boolean, text, text, text, text, text)
  from public, anon, authenticated;

-- Pet + owner display names for bell copy (never fails the trigger).
create or replace function public._pet_owner_label(p_pet_id text)
returns text language sql stable security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (select p.name || ' (' || coalesce(c.name, p."ownerName", 'owner')
            || ')'
       from public."Pet" p
       left join public."Client" c on c.id = p."ownerId"
      where p.id = p_pet_id),
    'A pet')
$$;
revoke all on function public._pet_owner_label(text)
  from public, anon, authenticated;

-- Appointments: mobile booking insert, customer cancel/reschedule,
-- and the staff-created initial customer notification.
create or replace function public._trg_appointment_mobile_notify()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare v_client text;
begin
  begin
    if tg_op = 'INSERT' then
      if public._is_staff_actor() then
        -- Staff-created: tell the owner now (same dedupe shape as the
        -- existing status-change trigger, so no double-send).
        select "ownerId" into v_client from public."Pet"
         where id = new."petId";
        v_client := coalesce(new."bookedByClientId", v_client);
        if v_client is not null then
          perform public.notify_customer(v_client, 'appointment',
            jsonb_build_object('appointmentId', new.id,
              'status', new.status, 'serviceName', new."serviceName",
              'start', new.start),
            '/appointments/' || new.id,
            'appt:' || new.id || ':' || new.status);
        end if;
      elsif new."bookedByClientId" is not null then
        perform public._clinic_notify_mobile(
          'BOOKING',
          case when new.status = 'REQUEST_PENDING'
               then 'New booking request: '
               else 'New booking: ' end
            || public._pet_owner_label(new."petId"),
          new."serviceName" || ' on '
            || to_char(new.start, 'Mon DD, HH12:MI AM')
            || ' — booked from the mobile app.',
          '/bookings', new."sickPet", 'mobile-booking',
          'mobile-booking:' || new.id, 'appointment:' || new.id,
          case when new."serviceKind" = 'GROOMING'
               then 'STAFF_GROOMER' end,
          'bookingRequests');
      end if;
    elsif tg_op = 'UPDATE' and not public._is_staff_actor()
          and new."bookedByClientId" is not null then
      if new.status = 'CANCELLED' and old.status <> 'CANCELLED' then
        perform public._clinic_notify_mobile(
          'BOOKING',
          'Booking cancelled by customer: '
            || public._pet_owner_label(new."petId"),
          new."serviceName" || ' on '
            || to_char(old.start, 'Mon DD, HH12:MI AM')
            || ' was cancelled from the mobile app.',
          '/bookings', false, 'mobile-booking-cancelled',
          'mobile-booking-cancelled:' || new.id,
          'appointment:' || new.id,
          case when new."serviceKind" = 'GROOMING'
               then 'STAFF_GROOMER' end,
          'bookingRequests');
      elsif new.start is distinct from old.start then
        perform public._clinic_notify_mobile(
          'BOOKING',
          'Booking rescheduled by customer: '
            || public._pet_owner_label(new."petId"),
          new."serviceName" || ' moved from '
            || to_char(old.start, 'Mon DD, HH12:MI AM') || ' to '
            || to_char(new.start, 'Mon DD, HH12:MI AM') || '.',
          '/bookings', false, 'mobile-booking-rescheduled',
          'mobile-booking-rescheduled:' || new.id || ':'
            || to_char(new.start, 'YYYYMMDDHH24MI'),
          'appointment:' || new.id,
          case when new."serviceKind" = 'GROOMING'
               then 'STAFF_GROOMER' end,
          'bookingRequests');
      end if;
    end if;
  exception when others then
    raise warning 'appointment mobile notify failed: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function public._trg_appointment_mobile_notify()
  from public, anon, authenticated;
drop trigger if exists appointment_mobile_notify
  on public."Appointment";
create trigger appointment_mobile_notify
  after insert or update on public."Appointment"
  for each row execute function public._trg_appointment_mobile_notify();

-- Reservations: mobile reserve_order insert (staff orders keep the
-- existing staff-side notifies; customer actor = clientId session or
-- service role, never a staff profile).
create or replace function public._trg_order_mobile_notify()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare v_name text;
begin
  begin
    if new."clientId" is not null and not public._is_staff_actor() then
      select name into v_name from public."Client"
       where id = new."clientId";
      perform public._clinic_notify_mobile(
        'ORDER',
        'New reservation: ' || coalesce(v_name, 'mobile customer'),
        'Pickup code ' || coalesce(new."pickupCode", '—')
          || ' reserved from the mobile app.',
        '/orders', false, 'mobile-reservation',
        'mobile-reservation:' || new.id, 'order:' || new.id);
    end if;
  exception when others then
    raise warning 'order mobile notify failed: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function public._trg_order_mobile_notify()
  from public, anon, authenticated;
drop trigger if exists order_mobile_notify on public."Order";
create trigger order_mobile_notify
  after insert on public."Order"
  for each row execute function public._trg_order_mobile_notify();

-- Chat: customer message -> staff bell + thread unread flag.
-- Thread created by a customer -> unread (message bell follows).
create or replace function public._trg_chat_mobile_notify()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare v_title text; v_client text;
begin
  begin
    if tg_table_name = 'Thread' then
      if new."clientId" is not null and not public._is_staff_actor()
         and not new.unread then
        update public."Thread" set unread = true,
               "updatedAt" = public._now_utc()
         where id = new.id;
      end if;
    elsif new.author = 'CUSTOMER' then
      update public."Thread" set unread = true,
             "updatedAt" = public._now_utc()
       where id = new."threadId";
      select title, "clientId" into v_title, v_client
        from public."Thread" where id = new."threadId";
      perform public._clinic_notify_mobile(
        'INBOX',
        'New message: ' || coalesce(v_title, 'customer chat'),
        left(coalesce(new.text, ''), 140),
        '/inbox', false, 'mobile-chat-message',
        'mobile-chat:' || new.id, 'thread:' || new."threadId");
    end if;
  exception when others then
    raise warning 'chat mobile notify failed: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function public._trg_chat_mobile_notify()
  from public, anon, authenticated;
drop trigger if exists thread_mobile_unread on public."Thread";
create trigger thread_mobile_unread
  after insert on public."Thread"
  for each row execute function public._trg_chat_mobile_notify();
drop trigger if exists chat_mobile_notify
  on public."ThreadMessage";
create trigger chat_mobile_notify
  after insert on public."ThreadMessage"
  for each row execute function public._trg_chat_mobile_notify();

-- Feedback: admin-facing (TEAM kind is admin/super-admin visible).
create or replace function public._trg_feedback_mobile_notify()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  begin
    if not public._is_staff_actor() then
      perform public._clinic_notify_mobile(
        'TEAM',
        'New feedback: ' || new.rating || '/5 for ' || new."petName",
        left(coalesce(new.comment, ''), 140),
        '/analytics', false, 'mobile-feedback',
        'mobile-feedback:' || new.id, 'feedback:' || new.id);
    end if;
  exception when others then
    raise warning 'feedback mobile notify failed: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function public._trg_feedback_mobile_notify()
  from public, anon, authenticated;
drop trigger if exists feedback_mobile_notify on public."Feedback";
create trigger feedback_mobile_notify
  after insert on public."Feedback"
  for each row execute function public._trg_feedback_mobile_notify();

-- Triage: mobile/ai-triage submission (staff-created cases keep the
-- existing staff flow; urgent = HIGH/URGENT reaches the vet bell).
create or replace function public._trg_triage_mobile_notify()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  begin
    if not public._is_staff_actor() then
      perform public._clinic_notify_mobile(
        'TRIAGE',
        'New triage case: ' || public._pet_owner_label(new."petId"),
        left(coalesce(new.summary, ''), 140)
          || ' (urgency ' || new.urgency::text || ')',
        '/triage', new.urgency in ('HIGH', 'URGENT'),
        'mobile-triage', 'mobile-triage:' || new.id,
        'triage:' || new.id, null, 'triageAlerts');
    end if;
  exception when others then
    raise warning 'triage mobile notify failed: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function public._trg_triage_mobile_notify()
  from public, anon, authenticated;
drop trigger if exists triage_mobile_notify on public."TriageCase";
create trigger triage_mobile_notify
  after insert on public."TriageCase"
  for each row execute function public._trg_triage_mobile_notify();
