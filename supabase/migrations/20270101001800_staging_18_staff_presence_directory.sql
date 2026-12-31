-- Migration 18 (staging): staff presence + directory from profiles.
-- Audit #31: staff_heartbeat(p_user_id) was service-role-only, so the
-- website could never heartbeat (presence empty, clinic_online()
-- false), and customer_staff_directory showed only legacy "User"
-- rows, not the actual staff profiles.
--
-- staff_heartbeat_me(): authenticated staff heartbeat themselves —
-- identity comes from auth.uid() -> ACTIVE profile, never from a
-- client-supplied id, so customers (no profile) cannot fake presence
-- and staff cannot heartbeat as someone else. Presence key stays the
-- legacy user id (what clinic_online/directory consumers expect),
-- falling back to the profile uuid for profile-only staff.
-- The old service-role staff_heartbeat(text) is untouched (mobile
-- backend may still use it).

create or replace function public.staff_heartbeat_me()
returns boolean language plpgsql security definer
set search_path = public, pg_temp
as $$
declare v_key text;
begin
  -- StaffPresence."userId" FKs to legacy "User": profile-only staff
  -- heartbeat under the seeded superadmin legacy row when they are
  -- the Super Admin; anyone else without a legacy row cannot be
  -- represented and returns false instead of erroring.
  select coalesce(p.legacy_user_id,
           case when p.access_role::text = 'SUPER_ADMIN'
                then 'carepaws-superadmin' end)
    into v_key
    from public.profiles p
   where p.id = auth.uid() and p.status = 'ACTIVE';
  if v_key is null or not exists (
       select 1 from public."User" u where u.id = v_key) then
    return false;
  end if;
  insert into public."StaffPresence" ("userId", "lastSeenAt")
  values (v_key, now())
  on conflict ("userId") do update set "lastSeenAt" = now();
  return true;
end $$;
revoke all on function public.staff_heartbeat_me()
  from public, anon;
grant execute on function public.staff_heartbeat_me()
  to authenticated;

-- Directory: ACTIVE staff profiles are the source of truth; legacy
-- User rows without a profile still show (mobile contract), legacy
-- rows linked to a profile are represented by the profile row, and
-- Admin/Super Admin stay hidden (directory = clinical staff).
create or replace view public.customer_staff_directory as
  select
    coalesce(p.legacy_user_id, p.id::text) as id,
    p.name as name,
    (case p.clinical_role::text
       when 'vet' then 'VET'
       when 'groomer' then 'GROOMER'
       else 'VET_ASSISTANT' end)::public."ClinicalRole"
      as "clinicalRole",
    upper(left(split_part(p.name, ' ', 1), 1)
          || left(split_part(p.name, ' ', 2), 1)) as initials,
    null::text as "photoUrl",
    null::text as focus,
    null::int as years,
    null::text as bio
  from public.profiles p
  where p.status = 'ACTIVE'
    and p.access_role::text in ('DOCTOR', 'STAFF_GROOMER')
  union all
  select u.id, u.name, u."clinicalRole", u.initials, u."photoUrl",
         u.focus, u.years, u.bio
  from public."User" u
  where u.status = 'ACTIVE'
    and u.id <> 'carepaws-superadmin'
    and not exists (
      select 1 from public.profiles p
       where p.legacy_user_id = u.id);
grant select on public.customer_staff_directory to authenticated;
