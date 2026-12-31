-- CarePaws STAGING staff layer — LOCAL BUILD, NOT APPLIED.
-- Target: carepaws-staging ONLY (never production). Additive around the
-- live customer/mobile contract: no customer table/column/function/
-- policy is dropped or replaced. See docs/STAGING-DIFF.md and
-- docs/STAGING-APPLY-CHECKLIST.md in this repo.


-- Base-schema gap: everything production has that staging lacks,
-- derived from a read-only diff on 2026-12-31 (docs/STAGING-DIFF.md).
-- Additive only. Staging-only customer tables/columns/enum values,
-- triggers, views, cron job and storage buckets are kept as-is.
begin;

-- Missing production enums (guarded; access_role/clinical_role/
-- profile_status arrive with the foundation migration next).
do $$ begin
  create type public."AnnouncementChannel" as enum ('IN_APP', 'SMS', 'EMAIL', 'PUSH');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."Appearance" as enum ('SYSTEM', 'LIGHT', 'DARK');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."InvoiceStatus" as enum ('PAID', 'UNPAID', 'OVERDUE');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."LeaveKind" as enum ('LEAVE', 'SHIFT_SWAP');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."LeaveStatus" as enum ('PENDING', 'APPROVED', 'DECLINED');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."NotificationKind" as enum ('BOOKING', 'TRIAGE', 'INBOX', 'ORDER', 'INVENTORY', 'REMINDER', 'ANNOUNCEMENT', 'TEAM');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."PromoDiscountType" as enum ('PERCENT', 'FIXED');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."PurchaseOrderStatus" as enum ('DRAFT', 'SENT', 'RECEIVED');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."ReminderScope" as enum ('CLINICAL', 'GROOMING');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public."TemplateChannel" as enum ('SMS', 'PUSH', 'BOTH');
exception when duplicate_object then null; end $$;

-- Missing production columns on shared tables.
alter table public."Announcement" add column if not exists "channel" public."AnnouncementChannel" default 'IN_APP'::"AnnouncementChannel" not null;
alter table public."Appointment" add column if not exists "notes" text;
alter table public."Appointment" add column if not exists "noShowAt" timestamp(3) without time zone;
alter table public."Appointment" add column if not exists "promoCode" text;
alter table public."Appointment" add column if not exists "discountCentavos" integer default 0 not null;
alter table public."AuditEntry" add column if not exists "at" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."AuditEntry" add column if not exists "actorId" text;
alter table public."AuditEntry" add column if not exists "actorName" text not null;
alter table public."AuditEntry" add column if not exists "action" text not null;
alter table public."AuditEntry" add column if not exists "target" text not null;
alter table public."AuditEntry" add column if not exists "detail" text not null;
alter table public."ClinicNotification" add column if not exists "kind" public."NotificationKind" not null;
alter table public."ClinicNotification" add column if not exists "title" text not null;
alter table public."ClinicNotification" add column if not exists "body" text not null;
alter table public."ClinicNotification" add column if not exists "at" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."ClinicNotification" add column if not exists "read" boolean default false not null;
alter table public."ClinicNotification" add column if not exists "href" text not null;
alter table public."ClinicNotification" add column if not exists "urgent" boolean;
alter table public."ClinicNotification" add column if not exists "reminderScope" public."ReminderScope";
alter table public."ClinicNotification" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."ClinicNotification" add column if not exists "actorId" text;
alter table public."ClinicNotification" add column if not exists "dedupeKey" text;
alter table public."ClinicNotification" add column if not exists "event" text;
alter table public."ClinicNotification" add column if not exists "recipientRole" public."AccessRole";
alter table public."ClinicNotification" add column if not exists "recipientUserId" text;
alter table public."ClinicNotification" add column if not exists "sourceRef" text;
alter table public."DayClose" add column if not exists "at" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."DayClose" add column if not exists "by" text not null;
alter table public."DayClose" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."Invoice" add column if not exists "spendCountedAt" timestamp(3) without time zone;
alter table public."LeaveRequest" add column if not exists "memberId" text not null;
alter table public."LeaveRequest" add column if not exists "memberName" text not null;
alter table public."LeaveRequest" add column if not exists "kind" public."LeaveKind" not null;
alter table public."LeaveRequest" add column if not exists "startDate" text not null;
alter table public."LeaveRequest" add column if not exists "endDate" text not null;
alter table public."LeaveRequest" add column if not exists "reason" text not null;
alter table public."LeaveRequest" add column if not exists "status" public."LeaveStatus" default 'PENDING'::"LeaveStatus" not null;
alter table public."LeaveRequest" add column if not exists "decidedBy" text;
alter table public."LeaveRequest" add column if not exists "decidedAt" timestamp(3) without time zone;
alter table public."LeaveRequest" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."LeaveRequest" add column if not exists "updatedAt" timestamp(3) without time zone not null;
alter table public."MessageTemplate" add column if not exists "name" text not null;
alter table public."MessageTemplate" add column if not exists "channel" public."TemplateChannel" not null;
alter table public."MessageTemplate" add column if not exists "category" text default 'General'::text not null;
alter table public."MessageTemplate" add column if not exists "body" text not null;
alter table public."MessageTemplate" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."MessageTemplate" add column if not exists "updatedAt" timestamp(3) without time zone not null;
alter table public."Order" add column if not exists "clientName" text;
alter table public."Order" add column if not exists "paidAt" timestamp(3) without time zone;
alter table public."Order" add column if not exists "promoCode" text;
alter table public."Order" add column if not exists "discountCentavos" integer default 0 not null;
alter table public."Order" add column if not exists "totalCentavos" integer;
alter table public."ProductBatch" add column if not exists "productId" text not null;
alter table public."ProductBatch" add column if not exists "batchCode" text not null;
alter table public."ProductBatch" add column if not exists "expiry" text not null;
alter table public."ProductBatch" add column if not exists "qty" integer not null;
alter table public."ProductBatch" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."ProductBatch" add column if not exists "updatedAt" timestamp(3) without time zone not null;
alter table public."PurchaseOrder" add column if not exists "supplierId" text not null;
alter table public."PurchaseOrder" add column if not exists "status" public."PurchaseOrderStatus" default 'DRAFT'::"PurchaseOrderStatus" not null;
alter table public."PurchaseOrder" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."PurchaseOrder" add column if not exists "updatedAt" timestamp(3) without time zone not null;
alter table public."PurchaseOrderLine" add column if not exists "purchaseOrderId" text not null;
alter table public."PurchaseOrderLine" add column if not exists "productId" text not null;
alter table public."PurchaseOrderLine" add column if not exists "qty" integer not null;
alter table public."PurchaseOrderLine" add column if not exists "unitPriceCentavos" integer not null;
alter table public."RefreshToken" add column if not exists "userId" text not null;
alter table public."RefreshToken" add column if not exists "tokenHash" text not null;
alter table public."RefreshToken" add column if not exists "familyId" text not null;
alter table public."RefreshToken" add column if not exists "expiresAt" timestamp(3) without time zone not null;
alter table public."RefreshToken" add column if not exists "revokedAt" timestamp(3) without time zone;
alter table public."RefreshToken" add column if not exists "replacedBy" text;
alter table public."RefreshToken" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."Refund" add column if not exists "orderId" text not null;
alter table public."Refund" add column if not exists "amountCentavos" integer not null;
alter table public."Refund" add column if not exists "reason" text not null;
alter table public."Refund" add column if not exists "at" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."Refund" add column if not exists "by" text not null;
alter table public."Refund" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."Reminder" add column if not exists "dedupeKey" text;
-- Service.role: staging has 2 live rows and uses staffRole/kind for
-- mobile; add nullable, backfill from staffRole/kind, keep nullable so
-- no mobile insert can break. Staff RPCs always set it.
alter table public."Service" add column if not exists role public."ClinicalRole";
update public."Service" set role = case
    when "staffRole" in ('VET','VET_ASSISTANT','GROOMER')
      then "staffRole"::public."ClinicalRole"
    when kind::text = 'GROOMING' then 'GROOMER'::public."ClinicalRole"
    else 'VET'::public."ClinicalRole" end
  where role is null;
alter table public."Service" alter column kind set default 'CLINICAL'::public."ServiceKind";
alter table public."StaffAvailability" add column if not exists "staffId" text not null;
alter table public."StaffAvailability" add column if not exists "days" jsonb not null;
alter table public."StaffAvailability" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."StaffAvailability" add column if not exists "updatedAt" timestamp(3) without time zone not null;
alter table public."Supplier" add column if not exists "name" text not null;
alter table public."Supplier" add column if not exists "contact" text not null;
alter table public."Supplier" add column if not exists "phone" text not null;
alter table public."Supplier" add column if not exists "email" text not null;
alter table public."Supplier" add column if not exists "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."Supplier" add column if not exists "updatedAt" timestamp(3) without time zone not null;
alter table public."Supplier" add column if not exists "active" boolean default true not null;
alter table public."User" add column if not exists "inviteExpiresAt" timestamp(3) without time zone;
alter table public."User" add column if not exists "inviteTokenHash" text;
alter table public."User" add column if not exists "appearance" public."Appearance" default 'SYSTEM'::"Appearance" not null;
alter table public."WaitingEntry" add column if not exists "visitCountedAt" timestamp(3) without time zone;
alter table public."WaitlistEntry" add column if not exists "petName" text not null;
alter table public."WaitlistEntry" add column if not exists "contact" text not null;
alter table public."WaitlistEntry" add column if not exists "note" text;
alter table public."WaitlistEntry" add column if not exists "notified" boolean default false not null;
alter table public."WaitlistEntry" add column if not exists "addedAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null;
alter table public."WaitlistEntry" add column if not exists "updatedAt" timestamp(3) without time zone not null;

-- Invoice.status: staging text, production "InvoiceStatus" enum.
-- Staging Invoice has 0 rows (verified 2026-12-31); the guard aborts
-- the whole migration if unexpected values ever appear, instead of
-- silently mangling billing data. JSON output is identical either
-- way, so mobile invoice reads are unaffected.
do $$ begin
  if exists (select 1 from public."Invoice"
             where status not in ('PAID','UNPAID','OVERDUE')) then
    raise exception 'Invoice.status has values outside InvoiceStatus; stop and review';
  end if;
  if (select data_type from information_schema.columns
      where table_schema='public' and table_name='Invoice'
        and column_name='status') = 'text' then
    alter table public."Invoice" alter column status drop default;
    alter table public."Invoice" alter column status
      type public."InvoiceStatus" using status::public."InvoiceStatus";
  end if;
end $$;
alter table public."Invoice" alter column status
  set default 'UNPAID'::public."InvoiceStatus";
-- Order.method stays the staging "PaymentMethod" enum (CASH/CARD/
-- GCASH, the live mobile contract). Production used title-case text;
-- the adapted staff RPCs write enum labels and map back to
-- Cash/Card/GCash in JSON. No column change here.

-- Production column defaults staging lacks (only affects inserts
-- that omit the column, which currently fail NOT NULL or store null;
-- staging-specific defaults on Reminder/Service/Pet are kept).
alter table public."AllergyFlag" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."AllergyFlag" alter column "note" set default ''::text;
alter table public."Announcement" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Announcement" alter column "status" set default 'DRAFT'::"AnnouncementStatus";
alter table public."Appointment" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Appointment" alter column "sickPet" set default false;
alter table public."Appointment" alter column "status" set default 'REQUEST_PENDING'::"AppointmentStatus";
alter table public."Branch" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Branch" alter column "sortOrder" set default 0;
alter table public."Client" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Client" alter column "joinedAt" set default CURRENT_TIMESTAMP;
alter table public."Client" alter column "unlinkedPets" set default ARRAY[]::text[];
alter table public."ClinicSettings" alter column "appearance" set default 'system'::text;
alter table public."ClinicSettings" alter column "clinicAddress" set default ''::text;
alter table public."ClinicSettings" alter column "clinicHours" set default ''::text;
alter table public."ClinicSettings" alter column "clinicName" set default 'CarePaws Veterinary Clinic'::text;
alter table public."ClinicSettings" alter column "clinicPhone" set default ''::text;
alter table public."ClinicSettings" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."ClinicSettings" alter column "id" set default 'current'::text;
alter table public."ClinicSettings" alter column "notifBookingRequests" set default true;
alter table public."ClinicSettings" alter column "notifPickupReady" set default true;
alter table public."ClinicSettings" alter column "notifTriageAlerts" set default true;
alter table public."ClinicSettings" alter column "reminderLeadHours" set default 24;
alter table public."ClinicSettings" alter column "slotMinutes" set default 30;
alter table public."DayClose" alter column "id" set default 'current'::text;
alter table public."Feedback" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Invoice" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Invoice" alter column "issuedAt" set default CURRENT_TIMESTAMP;
alter table public."LabResult" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Order" alter column "cancelRestocked" set default false;
alter table public."Order" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Order" alter column "placedAt" set default CURRENT_TIMESTAMP;
alter table public."Order" alter column "status" set default 'PAID'::"OrderStatus";
alter table public."Pet" alter column "allergies" set default ARRAY[]::text[];
alter table public."Pet" alter column "chronicConditions" set default ARRAY[]::text[];
alter table public."Pet" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Prescription" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Product" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Product" alter column "restricted" set default false;
alter table public."Product" alter column "stock" set default 0;
alter table public."RecurringRule" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."RecurringRule" alter column "status" set default 'ACTIVE'::"RecurringStatus";
alter table public."Reminder" alter column "status" set default 'PENDING'::"ReminderStatus";
alter table public."Thread" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."Thread" alter column "unread" set default false;
alter table public."ThreadMessage" alter column "at" set default CURRENT_TIMESTAMP;
alter table public."ThreadMessage" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."ThreadMessage" alter column "kind" set default 'TEXT'::"ChatKind";
alter table public."ThreadMessage" alter column "sentByMe" set default false;
alter table public."TimelineEntry" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."TriageCase" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."TriageCase" alter column "reviewStatus" set default 'NEW'::"TriageReviewStatus";
alter table public."User" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."User" alter column "status" set default 'ACTIVE'::"TeamMemberStatus";
alter table public."Vaccination" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."VisitNote" alter column "consentSigned" set default false;
alter table public."VisitNote" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."VisitNote" alter column "dischargeInstructions" set default ''::text;
alter table public."VisitNote" alter column "objective" set default ''::text;
alter table public."WaitingEntry" alter column "checkedInAt" set default CURRENT_TIMESTAMP;
alter table public."WaitingEntry" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."WaitingEntry" alter column "stage" set default 'WAITING'::"QueueStage";
alter table public."WeightEntry" alter column "createdAt" set default CURRENT_TIMESTAMP;
alter table public."_prisma_migrations" alter column "applied_steps_count" set default 0;
alter table public."_prisma_migrations" alter column "started_at" set default now();

-- Missing production tables (promo + migration tracking).
-- profiles/permission_overrides/rpc_rate_limits arrive with the
-- foundation / phase-5 migrations.
create table if not exists public."PromoCode" (
  "id" text not null,
  "code" text not null,
  "label" text not null,
  "detail" text not null,
  "active" boolean default true not null,
  "sortOrder" integer default 0 not null,
  "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null,
  "updatedAt" timestamp(3) without time zone not null,
  "discountType" public."PromoDiscountType" default 'PERCENT'::"PromoDiscountType" not null,
  "discountValue" integer default 0 not null,
  "serviceId" text,
  "oncePerPet" boolean default false not null,
  "usageLimit" integer,
  "remainingUses" integer,
  "expiresAt" timestamp(3) without time zone,
  constraint "PromoCode_pkey" PRIMARY KEY (id)
);
create table if not exists public."PromoRedemption" (
  "id" text not null,
  "promoCodeId" text not null,
  "code" text not null,
  "appointmentId" text,
  "orderId" text,
  "clientId" text,
  "petId" text,
  "oncePerPet" boolean default false not null,
  "discountCentavos" integer not null,
  "totalBeforeCentavos" integer not null,
  "totalAfterCentavos" integer not null,
  "createdAt" timestamp(3) without time zone default CURRENT_TIMESTAMP not null,
  constraint "PromoRedemption_pkey" PRIMARY KEY (id)
);
create table if not exists public."supabase_pure_migrations" (
  "name" text not null,
  "applied_at" timestamp with time zone default now() not null,
  constraint "supabase_pure_migrations_pkey" PRIMARY KEY (name)
);
alter table public."PromoCode" enable row level security;
alter table public."PromoRedemption" enable row level security;
alter table public.supabase_pure_migrations enable row level security;
revoke all on public.supabase_pure_migrations from anon, authenticated;

-- Missing foreign keys (guarded). ThreadMessage pet orphans were
-- verified 0 on 2026-12-31; the rest sit on empty stub tables.
do $$ begin
  alter table public."AuditEntry" add constraint "AuditEntry_actorId_fkey" FOREIGN KEY ("actorId") REFERENCES "User"(id) ON UPDATE CASCADE ON DELETE SET NULL;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."LeaveRequest" add constraint "LeaveRequest_memberId_fkey" FOREIGN KEY ("memberId") REFERENCES "User"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."ProductBatch" add constraint "ProductBatch_productId_fkey" FOREIGN KEY ("productId") REFERENCES "Product"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."PromoRedemption" add constraint "PromoRedemption_promoCodeId_fkey" FOREIGN KEY ("promoCodeId") REFERENCES "PromoCode"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."PurchaseOrder" add constraint "PurchaseOrder_supplierId_fkey" FOREIGN KEY ("supplierId") REFERENCES "Supplier"(id) ON UPDATE CASCADE ON DELETE RESTRICT;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."PurchaseOrderLine" add constraint "PurchaseOrderLine_productId_fkey" FOREIGN KEY ("productId") REFERENCES "Product"(id) ON UPDATE CASCADE ON DELETE RESTRICT;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."PurchaseOrderLine" add constraint "PurchaseOrderLine_purchaseOrderId_fkey" FOREIGN KEY ("purchaseOrderId") REFERENCES "PurchaseOrder"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."RefreshToken" add constraint "RefreshToken_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."Refund" add constraint "Refund_orderId_fkey" FOREIGN KEY ("orderId") REFERENCES "Order"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."StaffAvailability" add constraint "StaffAvailability_staffId_fkey" FOREIGN KEY ("staffId") REFERENCES "User"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."SupplierProduct" add constraint "SupplierProduct_productId_fkey" FOREIGN KEY ("productId") REFERENCES "Product"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."SupplierProduct" add constraint "SupplierProduct_supplierId_fkey" FOREIGN KEY ("supplierId") REFERENCES "Supplier"(id) ON UPDATE CASCADE ON DELETE CASCADE;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."ThreadMessage" add constraint "ThreadMessage_petId_fkey" FOREIGN KEY ("petId") REFERENCES "Pet"(id) ON UPDATE CASCADE ON DELETE SET NULL;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public."WaitingEntry" add constraint "WaitingEntry_invoiceId_fkey" FOREIGN KEY ("invoiceId") REFERENCES "Invoice"(id) ON UPDATE CASCADE ON DELETE SET NULL;
exception when duplicate_object then null; end $$;
-- SupplierProduct is an empty stub in staging (0 rows): give it the
-- production primary key and NOT NULLs.
do $$ begin
  alter table public."SupplierProduct"
    add constraint "SupplierProduct_pkey" primary key ("supplierId", "productId");
exception when duplicate_object or invalid_table_definition then null; end $$;
alter table public."SupplierProduct" alter column "supplierId" set not null;
alter table public."SupplierProduct" alter column "productId" set not null;

-- Missing production indexes (shared + new tables).
CREATE INDEX IF NOT EXISTS "AllergyFlag_petId_idx" ON public."AllergyFlag" USING btree ("petId");
CREATE INDEX IF NOT EXISTS "Announcement_createdAt_idx" ON public."Announcement" USING btree ("createdAt");
CREATE INDEX IF NOT EXISTS "Announcement_status_idx" ON public."Announcement" USING btree (status);
CREATE INDEX IF NOT EXISTS "Appointment_petId_idx" ON public."Appointment" USING btree ("petId");
CREATE INDEX IF NOT EXISTS "Appointment_staffId_start_idx" ON public."Appointment" USING btree ("staffId", start);
CREATE INDEX IF NOT EXISTS "Appointment_status_idx" ON public."Appointment" USING btree (status);
CREATE INDEX IF NOT EXISTS "AuditEntry_actorId_idx" ON public."AuditEntry" USING btree ("actorId");
CREATE INDEX IF NOT EXISTS "AuditEntry_at_idx" ON public."AuditEntry" USING btree (at);
CREATE INDEX IF NOT EXISTS "Client_name_idx" ON public."Client" USING btree (name);
CREATE INDEX IF NOT EXISTS "ClinicNotification_at_idx" ON public."ClinicNotification" USING btree (at);
CREATE UNIQUE INDEX IF NOT EXISTS "ClinicNotification_dedupeKey_key" ON public."ClinicNotification" USING btree ("dedupeKey");
CREATE INDEX IF NOT EXISTS "ClinicNotification_kind_idx" ON public."ClinicNotification" USING btree (kind);
CREATE INDEX IF NOT EXISTS "ClinicNotification_read_idx" ON public."ClinicNotification" USING btree (read);
CREATE INDEX IF NOT EXISTS "ClinicNotification_recipientUserId_idx" ON public."ClinicNotification" USING btree ("recipientUserId");
CREATE INDEX IF NOT EXISTS "ClinicNotification_sourceRef_idx" ON public."ClinicNotification" USING btree ("sourceRef");
CREATE INDEX IF NOT EXISTS "Feedback_createdAt_idx" ON public."Feedback" USING btree ("createdAt");
CREATE INDEX IF NOT EXISTS "Invoice_status_idx" ON public."Invoice" USING btree (status);
CREATE INDEX IF NOT EXISTS "LabResult_petId_date_idx" ON public."LabResult" USING btree ("petId", date);
CREATE INDEX IF NOT EXISTS "LeaveRequest_memberId_idx" ON public."LeaveRequest" USING btree ("memberId");
CREATE INDEX IF NOT EXISTS "LeaveRequest_status_idx" ON public."LeaveRequest" USING btree (status);
CREATE INDEX IF NOT EXISTS "Order_clientId_idx" ON public."Order" USING btree ("clientId");
CREATE INDEX IF NOT EXISTS "Order_placedAt_idx" ON public."Order" USING btree ("placedAt");
CREATE INDEX IF NOT EXISTS "Order_status_idx" ON public."Order" USING btree (status);
CREATE INDEX IF NOT EXISTS "OrderLine_productId_idx" ON public."OrderLine" USING btree ("productId");
CREATE INDEX IF NOT EXISTS "Pet_ownerEmail_idx" ON public."Pet" USING btree ("ownerEmail");
CREATE INDEX IF NOT EXISTS "Pet_ownerId_idx" ON public."Pet" USING btree ("ownerId");
CREATE INDEX IF NOT EXISTS "Prescription_petId_date_idx" ON public."Prescription" USING btree ("petId", date);
CREATE INDEX IF NOT EXISTS "Product_category_idx" ON public."Product" USING btree (category);
CREATE INDEX IF NOT EXISTS "Product_stock_idx" ON public."Product" USING btree (stock);
CREATE INDEX IF NOT EXISTS "ProductBatch_expiry_idx" ON public."ProductBatch" USING btree (expiry);
CREATE INDEX IF NOT EXISTS "ProductBatch_productId_idx" ON public."ProductBatch" USING btree ("productId");
CREATE INDEX IF NOT EXISTS "PromoCode_active_sortOrder_idx" ON public."PromoCode" USING btree (active, "sortOrder");
CREATE UNIQUE INDEX IF NOT EXISTS "PromoCode_code_key" ON public."PromoCode" USING btree (code);
CREATE UNIQUE INDEX IF NOT EXISTS "PromoCode_pkey" ON public."PromoCode" USING btree (id);
CREATE UNIQUE INDEX IF NOT EXISTS "PromoRedemption_appointmentId_key" ON public."PromoRedemption" USING btree ("appointmentId");
CREATE INDEX IF NOT EXISTS "PromoRedemption_clientId_idx" ON public."PromoRedemption" USING btree ("clientId");
CREATE UNIQUE INDEX IF NOT EXISTS "PromoRedemption_once_per_pet_key" ON public."PromoRedemption" USING btree ("promoCodeId", "petId") WHERE (("oncePerPet" = true) AND ("petId" IS NOT NULL));
CREATE UNIQUE INDEX IF NOT EXISTS "PromoRedemption_orderId_key" ON public."PromoRedemption" USING btree ("orderId");
CREATE INDEX IF NOT EXISTS "PromoRedemption_petId_idx" ON public."PromoRedemption" USING btree ("petId");
CREATE UNIQUE INDEX IF NOT EXISTS "PromoRedemption_pkey" ON public."PromoRedemption" USING btree (id);
CREATE INDEX IF NOT EXISTS "PromoRedemption_promoCodeId_idx" ON public."PromoRedemption" USING btree ("promoCodeId");
CREATE INDEX IF NOT EXISTS "PurchaseOrder_status_idx" ON public."PurchaseOrder" USING btree (status);
CREATE INDEX IF NOT EXISTS "PurchaseOrder_supplierId_idx" ON public."PurchaseOrder" USING btree ("supplierId");
CREATE INDEX IF NOT EXISTS "PurchaseOrderLine_productId_idx" ON public."PurchaseOrderLine" USING btree ("productId");
CREATE INDEX IF NOT EXISTS "RecurringRule_staffId_idx" ON public."RecurringRule" USING btree ("staffId");
CREATE INDEX IF NOT EXISTS "RecurringRule_status_idx" ON public."RecurringRule" USING btree (status);
CREATE INDEX IF NOT EXISTS "RefreshToken_familyId_idx" ON public."RefreshToken" USING btree ("familyId");
CREATE UNIQUE INDEX IF NOT EXISTS "RefreshToken_tokenHash_key" ON public."RefreshToken" USING btree ("tokenHash");
CREATE INDEX IF NOT EXISTS "RefreshToken_userId_idx" ON public."RefreshToken" USING btree ("userId");
CREATE INDEX IF NOT EXISTS "Refund_at_idx" ON public."Refund" USING btree (at);
CREATE INDEX IF NOT EXISTS "Refund_orderId_idx" ON public."Refund" USING btree ("orderId");
CREATE UNIQUE INDEX IF NOT EXISTS "Reminder_dedupeKey_key" ON public."Reminder" USING btree ("dedupeKey");
CREATE INDEX IF NOT EXISTS "Reminder_petId_idx" ON public."Reminder" USING btree ("petId");
CREATE INDEX IF NOT EXISTS "Reminder_status_dueAt_idx" ON public."Reminder" USING btree (status, "dueAt");
CREATE INDEX IF NOT EXISTS "Service_active_sortOrder_idx" ON public."Service" USING btree (active, "sortOrder");
CREATE UNIQUE INDEX IF NOT EXISTS "StaffAvailability_staffId_key" ON public."StaffAvailability" USING btree ("staffId");
CREATE UNIQUE INDEX IF NOT EXISTS "SupplierProduct_pkey" ON public."SupplierProduct" USING btree ("supplierId", "productId");
CREATE INDEX IF NOT EXISTS "SupplierProduct_productId_idx" ON public."SupplierProduct" USING btree ("productId");
CREATE INDEX IF NOT EXISTS "Thread_assigneeId_idx" ON public."Thread" USING btree ("assigneeId");
CREATE INDEX IF NOT EXISTS "Thread_clientId_idx" ON public."Thread" USING btree ("clientId");
CREATE INDEX IF NOT EXISTS "Thread_petId_idx" ON public."Thread" USING btree ("petId");
CREATE INDEX IF NOT EXISTS "ThreadMessage_petId_idx" ON public."ThreadMessage" USING btree ("petId");
CREATE INDEX IF NOT EXISTS "ThreadMessage_threadId_at_idx" ON public."ThreadMessage" USING btree ("threadId", at);
CREATE INDEX IF NOT EXISTS "TimelineEntry_petId_date_idx" ON public."TimelineEntry" USING btree ("petId", date);
CREATE UNIQUE INDEX IF NOT EXISTS "TriageCase_escalationAppointmentId_key" ON public."TriageCase" USING btree ("escalationAppointmentId");
CREATE INDEX IF NOT EXISTS "TriageCase_petId_idx" ON public."TriageCase" USING btree ("petId");
CREATE INDEX IF NOT EXISTS "TriageCase_reviewStatus_urgency_idx" ON public."TriageCase" USING btree ("reviewStatus", urgency);
CREATE INDEX IF NOT EXISTS "TriageCase_verdictById_idx" ON public."TriageCase" USING btree ("verdictById");
CREATE UNIQUE INDEX IF NOT EXISTS "User_inviteTokenHash_key" ON public."User" USING btree ("inviteTokenHash");
CREATE INDEX IF NOT EXISTS "User_role_idx" ON public."User" USING btree (role);
CREATE INDEX IF NOT EXISTS "User_status_idx" ON public."User" USING btree (status);
CREATE INDEX IF NOT EXISTS "Vaccination_petId_dueDate_idx" ON public."Vaccination" USING btree ("petId", "dueDate");
CREATE INDEX IF NOT EXISTS "VisitNote_petId_date_idx" ON public."VisitNote" USING btree ("petId", date);
CREATE UNIQUE INDEX IF NOT EXISTS "WaitingEntry_appointmentId_key" ON public."WaitingEntry" USING btree ("appointmentId");
CREATE UNIQUE INDEX IF NOT EXISTS "WaitingEntry_invoiceId_key" ON public."WaitingEntry" USING btree ("invoiceId");
CREATE INDEX IF NOT EXISTS "WaitingEntry_queueNumber_idx" ON public."WaitingEntry" USING btree ("queueNumber");
CREATE INDEX IF NOT EXISTS "WaitingEntry_stage_idx" ON public."WaitingEntry" USING btree (stage);
CREATE INDEX IF NOT EXISTS "WaitlistEntry_addedAt_idx" ON public."WaitlistEntry" USING btree ("addedAt");
CREATE UNIQUE INDEX IF NOT EXISTS "WeightEntry_petId_date_key" ON public."WeightEntry" USING btree ("petId", date);

-- Staging has 0 Branch rows; the website expects at least one.
-- Seed one from the existing ClinicSettings row (id 'settings'),
-- only when Branch is empty. Mobile does not read Branch directly
-- (branch_customer_read policy already exists and stays).
insert into public."Branch" (id, name, address, phone, hours, "sortOrder",
                             "createdAt", "updatedAt")
select 'branch-main', coalesce(nullif("clinicName",''),'CarePaws Veterinary Clinic'),
       coalesce("clinicAddress",''), coalesce("clinicPhone",''),
       coalesce("clinicHours",''), 0,
       (now() at time zone 'utc'), (now() at time zone 'utc')
  from public."ClinicSettings" where id = 'settings'
   and not exists (select 1 from public."Branch");
commit;
