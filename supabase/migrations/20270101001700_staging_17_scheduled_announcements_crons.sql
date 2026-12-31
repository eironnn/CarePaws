-- Migration 17 (staging): scheduled-announcement due sender +
-- reservation expiry cron. Audit #23/#18: schedule_announcement only
-- flipped status to SCHEDULED — nothing ever sent due announcements;
-- expire_reservations existed but was never scheduled.
--
-- scheduledFor is stored as Asia/Manila wall time text
-- ('YYYY-MM-DDTHH24:MI:SS', see schedule_announcement), so due-ness
-- compares against Manila wall time in the same format (lexical =
-- chronological for this fixed format). Sending flips status to SENT
-- through the same row update send_announcement performs, so the
-- migration-13 fan-out trigger fires, audienceCount is resolved the
-- same way, the staff bell gets the same dedupeKey
-- (announcement:sent:<id>, so undo_send_announcement retracts it),
-- and undo still works. Idempotent: only SCHEDULED rows, row-locked.

create or replace function public.send_due_announcements()
returns integer language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  a public."Announcement";
  v_now_manila text :=
    to_char(now() at time zone 'Asia/Manila', 'YYYY-MM-DD"T"HH24:MI:SS');
  v_sent int := 0;
  resolved int;
  v_channel text;
  delivery_note text;
begin
  for a in
    select * from public."Announcement"
     where status = 'SCHEDULED'
       and "scheduledFor" is not null
       and "scheduledFor" <= v_now_manila
     order by "scheduledFor"
     for update skip locked
  loop
    v_channel := coalesce(a.channel::text, 'IN_APP');
    resolved := public._audience_count(a.audience::text);
    update public."Announcement" set
      status = 'SENT', "sentAt" = public._now_utc(),
      "scheduledFor" = null,
      "audienceCount" = coalesce(a."audienceCount",
                                 case when resolved > 0 then resolved
                                      else 1284 end),
      "updatedAt" = public._now_utc()
    where id = a.id;
    delivery_note := case when v_channel = 'IN_APP'
      then 'Recorded in-app (customer app banner).'
      else 'Recorded in-app; ' || public._channel_label(v_channel)
           || ' delivery provider not connected.' end;
    insert into public."AuditEntry"
      (id, at, "actorId", "actorName", action, target, detail)
    values
      (public._new_id(), public._now_utc(), null,
       'System (scheduled)', 'Sent announcement', a.title,
       'Sent to ' || public._audience_label(a.audience::text)
         || ' via ' || public._channel_label(v_channel)
         || ' at its scheduled time. ' || delivery_note);
    perform public.notify_emit(jsonb_build_object(
      'kind', 'ANNOUNCEMENT',
      'title', 'Announcement sent: ' || a.title,
      'body', 'Sent to ' || public._audience_label(a.audience::text)
              || ' via ' || public._channel_label(v_channel)
              || ' at its scheduled time. ' || delivery_note,
      'href', '/announcements',
      'sourceRef', 'announcement:' || a.id,
      'event', 'announcement-sent',
      'dedupeKey', 'announcement:sent:' || a.id));
    v_sent := v_sent + 1;
  end loop;
  return v_sent;
end $$;
revoke all on function public.send_due_announcements()
  from public, anon, authenticated;
grant execute on function public.send_due_announcements()
  to service_role;

-- Cron wiring (guarded: local PGlite fixture has no pg_cron).
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job
                where jobname = 'carepaws-send-due-announcements') then
      perform cron.unschedule('carepaws-send-due-announcements');
    end if;
    perform cron.schedule('carepaws-send-due-announcements',
      '* * * * *', 'select public.send_due_announcements()');
    if to_regprocedure('public.expire_reservations()') is not null then
      if exists (select 1 from cron.job
                  where jobname = 'carepaws-expire-reservations') then
        perform cron.unschedule('carepaws-expire-reservations');
      end if;
      perform cron.schedule('carepaws-expire-reservations',
        '*/5 * * * *', 'select public.expire_reservations()');
    end if;
  end if;
end $$;
