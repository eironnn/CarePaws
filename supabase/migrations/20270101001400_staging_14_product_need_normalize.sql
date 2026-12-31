-- CarePaws STAGING — normalize Product.need to the mobile vocabulary.
-- Target: carepaws-staging ONLY (never production).
--
-- Bug (Lester, 2026-12-31): Add Product on the staging website failed
-- with: new row for relation "Product" violates check constraint
-- "Product_need_check". Staging (mobile backend) constrains need to
-- lowercase ('food','medicine','grooming','toy','accessory','all');
-- production has no such constraint and stores the website's legacy
-- capitalized labels ('Food','Medicine','Grooming','Toys',
-- 'Accessories' — CATEGORY_TO_NEED in lib/data.ts). add_product /
-- update_product insert the label verbatim.
--
-- Fix: BEFORE INSERT/UPDATE trigger maps any incoming need to the
-- mobile vocabulary (case/trim-insensitive; unknown/empty -> 'all').
-- The mobile check constraint stays untouched; every write path
-- (staff RPCs, direct SQL, future code) is covered.
--
-- Website read side: category is authoritative for display/filter/
-- photo (InventoryScreen uses p.category + categoryLabel); need is
-- only echoed in CSV export and undo payloads, both tolerant of the
-- lowercase value, and resolveProductCategory only consults need
-- when category is absent (UI always sends category). For contract
-- parity with production, _product_json maps back to the legacy
-- capitalized label; bootstrap() inlines to_jsonb(p) and therefore
-- returns the stored lowercase need, which is harmless per above.
--
-- Sibling staging-only CHECK constraints audited 2026-12-31 (25 in
-- staging vs 3 in production); no other staff-RPC landmine found:
--   Product_species_check      staff RPCs never write species
--                              (default '{}' satisfies <@)
--   Service_staffRole_check    create/update_service sync staffRole
--                              from validated role (VET/VET_ASSISTANT/
--                              GROOMER)
--   Service_duration/price     _service_validated enforces
--                              5..480 min and whole-peso price >= 0
--   Thread_kind_check          staff insert omits kind (default
--                              'clinic')
--   Prescription_refills_check staff insert omits refills (default 0)
--   Client_language/customerId staff insert omits both (defaults
--                              'en' / null)
--   ClinicSettings_bookingCapacity staff RPCs never write it
--                              (default 1)
--   Pet_photoSetBy_check       staff RPCs never write it (null)
--   CustomerNotification_kind  already includes 'announcement'
--                              (migration 13)
--   AccountStatusEvent/AppRelease/HelpEntry/Offer checks: mobile-only
--                              tables, no staff write path.

create or replace function public._normalize_product_need()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.need := case lower(btrim(coalesce(new.need, '')))
    when 'food' then 'food'
    when 'medicine' then 'medicine'
    when 'grooming' then 'grooming'
    when 'toy' then 'toy'
    when 'toys' then 'toy'
    when 'accessory' then 'accessory'
    when 'accessories' then 'accessory'
    when 'all' then 'all'
    else 'all'
  end;
  return new;
end $$;

drop trigger if exists product_normalize_need on public."Product";
create trigger product_normalize_need
  before insert or update of need on public."Product"
  for each row execute function public._normalize_product_need();

-- Backfill any legacy capitalized rows (none expected in staging;
-- guarded so re-running is a no-op). The trigger normalizes on the
-- way through regardless.
update public."Product"
   set need = need
 where need not in ('food','medicine','grooming','toy','accessory','all');

-- _product_json: return the legacy capitalized need label so staff
-- RPC responses match the production contract. Stored value (and
-- the customer_products view the mobile app reads) stays lowercase.
create or replace function public._product_json(
  p public."Product", with_batches boolean)
returns jsonb language sql stable security definer
set search_path = public, pg_temp
as $$
  select to_jsonb(p) || jsonb_build_object(
    'need', case p.need
              when 'food' then 'Food'
              when 'medicine' then 'Medicine'
              when 'grooming' then 'Grooming'
              when 'toy' then 'Toys'
              when 'accessory' then 'Accessories'
              else 'All' end,
    'price', p."priceCentavos" / 100.0,
    'signoff', case when p."signoffById" is not null
                     and p."signoffAt" is not null
               then jsonb_build_object('by', p."signoffById",
                                       'at', public._iso_z(p."signoffAt"))
               else null end,
    'signoffAt', public._iso_z(p."signoffAt"),
    'lowStock', p.stock > 0 and p.stock <= 6,
    'outOfStock', p.stock = 0,
    'createdAt', public._iso_z(p."createdAt"),
    'updatedAt', public._iso_z(p."updatedAt"))
    || case when with_batches then jsonb_build_object('batches',
         coalesce((select jsonb_agg(public._product_batch_json(b)
                                     order by b.expiry asc)
                     from public."ProductBatch" b
                    where b."productId" = p.id), '[]'::jsonb))
       else '{}'::jsonb end
$$;
revoke all on function public._product_json(public."Product", boolean)
  from public, anon, authenticated;
