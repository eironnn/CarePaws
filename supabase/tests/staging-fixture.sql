-- Staging-shaped fixture for local PGlite tests ONLY.
-- Generated from a read-only schema snapshot of carepaws-staging
-- (2026-12-31): enums, tables/columns/defaults, PKs, RLS + customer
-- policies, customer views. Customer function BODIES are stubs with
-- the real signatures (contract surface), except current_client_id/
-- owns_pet which mirror the observed policy semantics. No real data.
create schema auth;
create table auth.users (id uuid primary key, email text);
create or replace function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
create role anon; create role authenticated; create role service_role bypassrls;
grant usage on schema public to anon, authenticated, service_role;

create type public."AccessRole" as enum ('ADMIN', 'DOCTOR', 'STAFF_GROOMER');
create type public."AllergySeverity" as enum ('MILD', 'MODERATE', 'SEVERE');
create type public."AnnouncementAudience" as enum ('ALL', 'APP_USERS');
create type public."AnnouncementStatus" as enum ('DRAFT', 'SCHEDULED', 'SENT');
create type public."AppointmentStatus" as enum ('CONFIRMED', 'REQUEST_PENDING', 'BOOKED', 'BEING_GROOMED', 'READY_FOR_PICKUP', 'COMPLETED', 'CANCELLED');
create type public."ChatAuthor" as enum ('AI', 'VET_ASSISTANT', 'VET', 'GROOMER', 'CUSTOMER');
create type public."ChatKind" as enum ('TEXT', 'IMAGE', 'TRIAGE_HANDOFF', 'SYSTEM');
create type public."ClinicalRole" as enum ('VET', 'VET_ASSISTANT', 'GROOMER');
create type public."LabFlag" as enum ('NORMAL', 'ABNORMAL');
create type public."OrderStatus" as enum ('PENDING_PAYMENT', 'PAID', 'PREPARING', 'READY_FOR_PICKUP', 'PICKED_UP', 'CANCELLED');
create type public."PaymentMethod" as enum ('CASH', 'CARD', 'GCASH');
create type public."QueueStage" as enum ('WAITING', 'IN_ROOM', 'DONE');
create type public."RecurringFrequency" as enum ('WEEKLY', 'BIWEEKLY');
create type public."RecurringStatus" as enum ('ACTIVE', 'PAUSED');
create type public."ReminderStatus" as enum ('PENDING', 'SENT', 'DISMISSED');
create type public."ReminderType" as enum ('VACCINE', 'CHECKUP', 'GROOMING', 'CUSTOM');
create type public."ServiceKind" as enum ('CLINICAL', 'GROOMING');
create type public."Species" as enum ('DOG', 'CAT');
create type public."TeamMemberStatus" as enum ('ACTIVE', 'INVITED', 'DEACTIVATED');
create type public."TriageReviewStatus" as enum ('NEW', 'REVIEWED');
create type public."TriageRoute" as enum ('BOOK', 'CHAT', 'HOME_CARE', 'EMERGENCY');
create type public."TriageUrgency" as enum ('LOW', 'MODERATE', 'HIGH', 'URGENT');
create type public."TriageVerdict" as enum ('CONFIRMED', 'ADJUSTED', 'DISMISSED');
create table public."AccountStatusEvent" (
  "id" text default (gen_random_uuid())::text not null,
  "clientId" text not null,
  "event" text not null,
  "actor" text not null,
  "reason" text,
  "createdAt" timestamp with time zone default now() not null,
  constraint "AccountStatusEvent_pkey" PRIMARY KEY (id)
);
alter table public."AccountStatusEvent" enable row level security;
create table public."AiKnowledgeEntry" (
  "id" text default (gen_random_uuid())::text not null,
  "category" text not null,
  "title" text not null,
  "contentEn" text not null,
  "contentFil" text,
  "enabled" boolean default true not null,
  "sortOrder" integer default 0 not null,
  "createdAt" timestamp with time zone default now() not null,
  "updatedAt" timestamp with time zone default now() not null,
  constraint "AiKnowledgeEntry_pkey" PRIMARY KEY (id)
);
alter table public."AiKnowledgeEntry" enable row level security;
create table public."AiReplyClaim" (
  "customerMessageId" text not null,
  "clientId" text not null,
  "status" text default 'claimed'::text not null,
  "aiMessageId" text,
  "createdAt" timestamp with time zone default now() not null,
  "updatedAt" timestamp with time zone default now() not null,
  constraint "AiReplyClaim_pkey" PRIMARY KEY ("customerMessageId")
);
alter table public."AiReplyClaim" enable row level security;
create table public."AiTriageAttempt" (
  "id" text not null,
  "clientId" text not null,
  "createdAt" timestamp with time zone default now() not null,
  constraint "AiTriageAttempt_pkey" PRIMARY KEY (id)
);
alter table public."AiTriageAttempt" enable row level security;
create table public."AllergyFlag" (
  "id" text not null,
  "petId" text not null,
  "allergen" text not null,
  "severity" public."AllergySeverity" not null,
  "note" text not null,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  constraint "AllergyFlag_pkey" PRIMARY KEY (id)
);
alter table public."AllergyFlag" enable row level security;
create table public."Announcement" (
  "id" text not null,
  "title" text not null,
  "body" text not null,
  "audience" public."AnnouncementAudience" not null,
  "status" public."AnnouncementStatus" not null,
  "scheduledFor" text,
  "sentAt" timestamp(3) without time zone,
  "audienceCount" integer,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  constraint "Announcement_pkey" PRIMARY KEY (id)
);
alter table public."Announcement" enable row level security;
create table public."AppRelease" (
  "id" text default (gen_random_uuid())::text not null,
  "versionCode" integer not null,
  "versionName" text not null,
  "downloadUrl" text not null,
  "notesEn" text not null,
  "notesFil" text,
  "minSupportedVersionCode" integer default 0 not null,
  "enabled" boolean default false not null,
  "publishedAt" timestamp with time zone,
  "createdAt" timestamp with time zone default now() not null,
  "updatedAt" timestamp with time zone default now() not null,
  constraint "AppRelease_pkey" PRIMARY KEY (id)
);
alter table public."AppRelease" enable row level security;
create table public."Appointment" (
  "id" text not null,
  "petId" text not null,
  "serviceId" text not null,
  "serviceName" text not null,
  "serviceKind" public."ServiceKind" not null,
  "staffId" text not null,
  "start" timestamp(3) without time zone not null,
  "durationMinutes" integer not null,
  "status" public."AppointmentStatus" not null,
  "price" integer not null,
  "sickPet" boolean not null,
  "triageSummary" text,
  "groomingIntake" jsonb,
  "cancelNote" text,
  "recurringRuleId" text,
  "previousStart" timestamp(3) without time zone,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "bookedByClientId" text,
  "idempotencyKey" text,
  constraint "Appointment_pkey" PRIMARY KEY (id)
);
alter table public."Appointment" enable row level security;
create table public."AuditEntry" (
  "id" text not null,
  constraint "AuditEntry_pkey" PRIMARY KEY (id)
);
alter table public."AuditEntry" enable row level security;
create table public."Branch" (
  "id" text not null,
  "name" text not null,
  "address" text not null,
  "phone" text not null,
  "hours" text not null,
  "sortOrder" integer not null,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  constraint "Branch_pkey" PRIMARY KEY (id)
);
alter table public."Branch" enable row level security;
create table public."Client" (
  "id" text not null,
  "name" text not null,
  "phone" text not null,
  "phoneDigits" text not null,
  "email" text,
  "address" text,
  "unlinkedPets" text[],
  "joinedAt" timestamp(3) without time zone not null,
  "visitCount" integer default 0 not null,
  "lifetimeSpend" integer default 0 not null,
  "noShows" integer default 0 not null,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "authUserId" uuid,
  "customerId" text,
  "language" text default 'en'::text not null,
  "photoPath" text,
  "reminderPrefs" jsonb default '{}'::jsonb not null,
  "disabledAt" timestamp with time zone,
  "disabledReason" text,
  constraint "Client_pkey" PRIMARY KEY (id)
);
alter table public."Client" enable row level security;
create table public."ClinicNotification" (
  "id" text not null,
  constraint "ClinicNotification_pkey" PRIMARY KEY (id)
);
alter table public."ClinicNotification" enable row level security;
create table public."ClinicSettings" (
  "id" text not null,
  "clinicName" text not null,
  "clinicPhone" text not null,
  "clinicAddress" text not null,
  "clinicHours" text not null,
  "slotMinutes" integer not null,
  "reminderLeadHours" integer not null,
  "notifBookingRequests" boolean not null,
  "notifTriageAlerts" boolean not null,
  "notifPickupReady" boolean not null,
  "appearance" text not null,
  "permissionOverrides" jsonb,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "operatingHours" jsonb,
  "bookingHorizonDays" integer default 60 not null,
  "bookingCapacity" integer default 1 not null,
  "ownerChangeWindowHours" integer default 4 not null,
  "reservationHoldHours" integer default 48 not null,
  constraint "ClinicSettings_pkey" PRIMARY KEY (id)
);
alter table public."ClinicSettings" enable row level security;
create table public."CustomerNotification" (
  "id" text default (gen_random_uuid())::text not null,
  "clientId" text not null,
  "kind" text not null,
  "params" jsonb default '{}'::jsonb not null,
  "route" text,
  "sourceRef" text,
  "readAt" timestamp with time zone,
  "createdAt" timestamp with time zone default now() not null,
  constraint "CustomerNotification_pkey" PRIMARY KEY (id),
  constraint "CustomerNotification_sourceRef_key" UNIQUE ("sourceRef"),
  constraint "CustomerNotification_kind_check"
    CHECK (kind = ANY (ARRAY['appointment','reservation','chat',
                             'reminder','record','announcement']))
);
alter table public."CustomerNotification" enable row level security;
create table public."DayClose" (
  "id" text not null,
  constraint "DayClose_pkey" PRIMARY KEY (id)
);
alter table public."DayClose" enable row level security;
create table public."Feedback" (
  "id" text not null,
  "ownerId" text,
  "petName" text not null,
  "rating" integer not null,
  "comment" text not null,
  "serviceId" text,
  "createdAt" timestamp(3) without time zone not null,
  constraint "Feedback_pkey" PRIMARY KEY (id)
);
alter table public."Feedback" enable row level security;
create table public."HelpEntry" (
  "id" text default (gen_random_uuid())::text not null,
  "kind" text not null,
  "locale" text not null,
  "category" text,
  "question" text not null,
  "answer" text not null,
  "active" boolean default false not null,
  "sortOrder" integer default 0 not null,
  "createdAt" timestamp with time zone default now() not null,
  "updatedAt" timestamp with time zone default now() not null,
  constraint "HelpEntry_pkey" PRIMARY KEY (id)
);
alter table public."HelpEntry" enable row level security;
create table public."IdLoginAttempt" (
  "id" text default (gen_random_uuid())::text not null,
  "ipHash" text not null,
  "customerId" text,
  "success" boolean default false not null,
  "createdAt" timestamp with time zone default now() not null,
  constraint "IdLoginAttempt_pkey" PRIMARY KEY (id)
);
alter table public."IdLoginAttempt" enable row level security;
create table public."Invoice" (
  "id" text not null,
  "ownerId" text,
  "petName" text not null,
  "ownerName" text not null,
  "ownerEmail" text,
  "visitDate" text not null,
  "description" text not null,
  "amount" integer not null,
  "status" text not null,
  "issuedAt" timestamp(3) without time zone not null,
  "dueAt" timestamp(3) without time zone not null,
  "paidAt" timestamp(3) without time zone,
  "method" public."PaymentMethod",
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  constraint "Invoice_pkey" PRIMARY KEY (id)
);
alter table public."Invoice" enable row level security;
create table public."LabResult" (
  "id" text not null,
  "petId" text not null,
  "name" text not null,
  "date" text not null,
  "result" text not null,
  "flag" public."LabFlag" not null,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "releasedAt" timestamp with time zone,
  constraint "LabResult_pkey" PRIMARY KEY (id)
);
alter table public."LabResult" enable row level security;
create table public."LeaveRequest" (
  "id" text not null,
  constraint "LeaveRequest_pkey" PRIMARY KEY (id)
);
alter table public."LeaveRequest" enable row level security;
create table public."MessageTemplate" (
  "id" text not null,
  constraint "MessageTemplate_pkey" PRIMARY KEY (id)
);
alter table public."MessageTemplate" enable row level security;
create table public."Offer" (
  "id" text default (gen_random_uuid())::text not null,
  "title" text not null,
  "titleFil" text,
  "body" text,
  "bodyFil" text,
  "imagePath" text,
  "startsAt" timestamp with time zone,
  "endsAt" timestamp with time zone,
  "active" boolean default false not null,
  "sortOrder" integer default 0 not null,
  "createdAt" timestamp with time zone default now() not null,
  "updatedAt" timestamp with time zone default now() not null,
  constraint "Offer_pkey" PRIMARY KEY (id)
);
alter table public."Offer" enable row level security;
create table public."Order" (
  "id" text not null,
  "placedAt" timestamp(3) without time zone not null,
  "status" public."OrderStatus" not null,
  "pickupCode" text not null,
  "method" public."PaymentMethod" not null,
  "previousStatus" public."OrderStatus",
  "cancelPreviousStatus" public."OrderStatus",
  "cancelRestocked" boolean not null,
  "cancelRefundId" text,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "clientId" text,
  "expiresAt" timestamp with time zone,
  "idempotencyKey" text,
  constraint "Order_pkey" PRIMARY KEY (id)
);
alter table public."Order" enable row level security;
create table public."OrderLine" (
  "id" text not null,
  "orderId" text not null,
  "productId" text not null,
  "qty" integer not null,
  "unitPriceCentavos" integer not null,
  constraint "OrderLine_pkey" PRIMARY KEY (id)
);
alter table public."OrderLine" enable row level security;
create table public."Pet" (
  "id" text not null,
  "name" text not null,
  "species" public."Species" not null,
  "breed" text not null,
  "sex" text not null,
  "birthDate" timestamp(3) without time zone not null,
  "weightKg" double precision,
  "microchip" text,
  "photoUrl" text,
  "petCode" text default ('CP-'::text || substr(replace((gen_random_uuid())::text, '-'::text, ''::text), 1, 10)) not null,
  "allergies" text[],
  "chronicConditions" text[],
  "ownerId" text,
  "ownerName" text not null,
  "ownerPhone" text,
  "ownerEmail" text,
  "ownerAddress" text,
  "vitals" jsonb,
  "docs" jsonb,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "heightCm" double precision,
  "lengthCm" double precision,
  "colorArgb" bigint,
  "photoPath" text,
  "pendingPhotoPath" text,
  "photoSetBy" text,
  "archivedAt" timestamp with time zone,
  "birthDateEstimated" boolean default false not null,
  "notes" text,
  constraint "Pet_pkey" PRIMARY KEY (id)
);
alter table public."Pet" enable row level security;
create table public."Prescription" (
  "id" text not null,
  "petId" text not null,
  "medication" text not null,
  "dosage" text not null,
  "instructions" text not null,
  "date" text not null,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "clientId" text,
  "productId" text,
  "issuedById" text,
  "issuedAt" timestamp with time zone,
  "expiresAt" timestamp with time zone,
  "refills" integer default 0 not null,
  "active" boolean default true not null,
  constraint "Prescription_pkey" PRIMARY KEY (id)
);
alter table public."Prescription" enable row level security;
create table public."Product" (
  "id" text not null,
  "name" text not null,
  "priceCentavos" integer not null,
  "stock" integer not null,
  "restricted" boolean not null,
  "need" text not null,
  "category" text not null,
  "photoUrl" text,
  "signoffById" text,
  "signoffAt" timestamp(3) without time zone,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "customerVisible" boolean default false not null,
  "description" text,
  "tagline" text,
  "species" text[] default '{}'::text[] not null,
  "icon" text,
  "sortOrder" integer default 0 not null,
  constraint "Product_pkey" PRIMARY KEY (id),
  constraint "Product_need_check"
    CHECK (need = ANY (ARRAY['food','medicine','grooming','toy',
                             'accessory','all'])),
  constraint "Product_species_check"
    CHECK (species <@ ARRAY['DOG','CAT','dog','cat'])
);
alter table public."Product" enable row level security;
create table public."ProductBatch" (
  "id" text not null,
  constraint "ProductBatch_pkey" PRIMARY KEY (id)
);
alter table public."ProductBatch" enable row level security;
create table public."PurchaseOrder" (
  "id" text not null,
  constraint "PurchaseOrder_pkey" PRIMARY KEY (id)
);
alter table public."PurchaseOrder" enable row level security;
create table public."PurchaseOrderLine" (
  "id" text not null,
  constraint "PurchaseOrderLine_pkey" PRIMARY KEY (id)
);
alter table public."PurchaseOrderLine" enable row level security;
create table public."RecurringRule" (
  "id" text not null,
  "label" text not null,
  "petId" text not null,
  "serviceId" text not null,
  "serviceName" text not null,
  "serviceKind" public."ServiceKind" not null,
  "staffId" text not null,
  "weekday" integer not null,
  "time" text not null,
  "frequency" public."RecurringFrequency" not null,
  "status" public."RecurringStatus" not null,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  constraint "RecurringRule_pkey" PRIMARY KEY (id)
);
alter table public."RecurringRule" enable row level security;
create table public."RefreshToken" (
  "id" text not null,
  constraint "RefreshToken_pkey" PRIMARY KEY (id)
);
alter table public."RefreshToken" enable row level security;
create table public."Refund" (
  "id" text not null,
  constraint "Refund_pkey" PRIMARY KEY (id)
);
alter table public."Refund" enable row level security;
create table public."Reminder" (
  "id" text not null,
  "petId" text not null,
  "type" public."ReminderType" not null,
  "label" text not null,
  "dueAt" text not null,
  "status" public."ReminderStatus" not null,
  "source" text,
  "sentAt" timestamp(3) without time zone,
  "createdAt" timestamp(3) without time zone default (now() AT TIME ZONE 'Asia/Manila'::text) not null,
  "updatedAt" timestamp(3) without time zone default (now() AT TIME ZONE 'Asia/Manila'::text) not null,
  "dueAtTs" timestamp with time zone,
  "dismissedAt" timestamp with time zone,
  "params" jsonb default '{}'::jsonb not null,
  constraint "Reminder_pkey" PRIMARY KEY (id)
);
alter table public."Reminder" enable row level security;
create table public."Service" (
  "id" text default (gen_random_uuid())::text not null,
  "name" text not null,
  "nameFil" text,
  "kind" public."ServiceKind" not null,
  "blurb" text,
  "blurbFil" text,
  "icon" text,
  "durationMinutes" integer not null,
  "priceCentavos" integer not null,
  "staffRole" text,
  "grooming" boolean default false not null,
  "routine" boolean default false not null,
  "active" boolean default true not null,
  "sortOrder" integer default 0 not null,
  "createdAt" timestamp with time zone default now() not null,
  "updatedAt" timestamp with time zone default now() not null,
  constraint "Service_pkey" PRIMARY KEY (id)
);
alter table public."Service" enable row level security;
create table public."StaffAvailability" (
  "id" text not null,
  constraint "StaffAvailability_pkey" PRIMARY KEY (id)
);
alter table public."StaffAvailability" enable row level security;
create table public."StaffPresence" (
  "userId" text not null,
  "lastSeenAt" timestamp with time zone default now() not null,
  constraint "StaffPresence_pkey" PRIMARY KEY ("userId")
);
alter table public."StaffPresence" enable row level security;
create table public."Supplier" (
  "id" text not null,
  constraint "Supplier_pkey" PRIMARY KEY (id)
);
alter table public."Supplier" enable row level security;
create table public."SupplierProduct" (
  "supplierId" text,
  "productId" text
);
alter table public."SupplierProduct" enable row level security;
create table public."Thread" (
  "id" text not null,
  "title" text not null,
  "subtitle" text not null,
  "badge" text,
  "unread" boolean not null,
  "petId" text,
  "assigneeId" text,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "clientId" text,
  "kind" text default 'clinic'::text not null,
  constraint "Thread_pkey" PRIMARY KEY (id)
);
alter table public."Thread" enable row level security;
create table public."ThreadMessage" (
  "id" text not null,
  "threadId" text not null,
  "author" public."ChatAuthor" not null,
  "authorUserId" text,
  "text" text not null,
  "at" timestamp(3) without time zone not null,
  "kind" public."ChatKind" not null,
  "petId" text,
  "sentByMe" boolean not null,
  "createdAt" timestamp(3) without time zone not null,
  "authorClientId" text,
  "replyToId" text,
  constraint "ThreadMessage_pkey" PRIMARY KEY (id)
);
alter table public."ThreadMessage" enable row level security;
create table public."TimelineEntry" (
  "id" text not null,
  "petId" text not null,
  "date" text not null,
  "title" text not null,
  "detail" text not null,
  "role" public."ClinicalRole" not null,
  "staffName" text not null,
  "createdAt" timestamp(3) without time zone not null,
  "releasedAt" timestamp with time zone,
  constraint "TimelineEntry_pkey" PRIMARY KEY (id)
);
alter table public."TimelineEntry" enable row level security;
create table public."TriageCase" (
  "id" text not null,
  "petId" text not null,
  "summary" text not null,
  "urgency" public."TriageUrgency" not null,
  "previousUrgency" public."TriageUrgency",
  "recommendation" text not null,
  "route" public."TriageRoute" not null,
  "reviewStatus" public."TriageReviewStatus" not null,
  "verdict" public."TriageVerdict",
  "verdictById" text,
  "verdictNote" text,
  "verdictAt" timestamp(3) without time zone,
  "escalationAppointmentId" text,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "clientId" text,
  "answers" jsonb,
  "sections" jsonb,
  "serviceId" text,
  constraint "TriageCase_pkey" PRIMARY KEY (id)
);
alter table public."TriageCase" enable row level security;
create table public."User" (
  "id" text not null,
  "email" text not null,
  "passwordHash" text not null,
  "name" text not null,
  "role" public."AccessRole" not null,
  "clinicalRole" public."ClinicalRole",
  "status" public."TeamMemberStatus" not null,
  "initials" text,
  "photoUrl" text,
  "focus" text,
  "years" integer,
  "bio" text,
  "contact" text,
  "notificationPrefs" jsonb,
  "invitedAt" timestamp(3) without time zone,
  "deactivatedAt" timestamp(3) without time zone,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  constraint "User_pkey" PRIMARY KEY (id)
);
alter table public."User" enable row level security;
create table public."Vaccination" (
  "id" text not null,
  "petId" text not null,
  "name" text not null,
  "dateGiven" text not null,
  "dueDate" text not null,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  constraint "Vaccination_pkey" PRIMARY KEY (id)
);
alter table public."Vaccination" enable row level security;
create table public."VisitNote" (
  "id" text not null,
  "petId" text not null,
  "authorId" text,
  "date" text not null,
  "vet" text not null,
  "subjective" text not null,
  "objective" text not null,
  "assessment" text not null,
  "plan" text not null,
  "dischargeInstructions" text not null,
  "consentSigned" boolean not null,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  "releasedAt" timestamp with time zone,
  constraint "VisitNote_pkey" PRIMARY KEY (id)
);
alter table public."VisitNote" enable row level security;
create table public."WaitingEntry" (
  "id" text not null,
  "appointmentId" text not null,
  "queueNumber" integer not null,
  "stage" public."QueueStage" not null,
  "checkedInAt" timestamp(3) without time zone not null,
  "invoiceId" text,
  "createdAt" timestamp(3) without time zone not null,
  "updatedAt" timestamp(3) without time zone not null,
  constraint "WaitingEntry_pkey" PRIMARY KEY (id)
);
alter table public."WaitingEntry" enable row level security;
create table public."WaitlistEntry" (
  "id" text not null,
  constraint "WaitlistEntry_pkey" PRIMARY KEY (id)
);
alter table public."WaitlistEntry" enable row level security;
create table public."WeightEntry" (
  "id" text not null,
  "petId" text not null,
  "date" text not null,
  "kg" double precision not null,
  "createdAt" timestamp(3) without time zone not null,
  constraint "WeightEntry_pkey" PRIMARY KEY (id)
);
alter table public."WeightEntry" enable row level security;
create table public."_prisma_migrations" (
  "id" varchar not null,
  "checksum" varchar not null,
  "finished_at" timestamp with time zone,
  "migration_name" varchar not null,
  "logs" text,
  "rolled_back_at" timestamp with time zone,
  "started_at" timestamp with time zone not null,
  "applied_steps_count" integer not null,
  constraint "_prisma_migrations_pkey" PRIMARY KEY (id)
);
alter table public."_prisma_migrations" enable row level security;

-- Customer contract functions (signatures real; bodies stubbed)
create or replace function public.current_client_id() returns text
language sql stable security definer set search_path=public,pg_temp as
$$ select id from public."Client" where "authUserId" = auth.uid() $$;
create or replace function public.owns_pet(p_pet_id text) returns boolean
language sql stable security definer set search_path=public,pg_temp as
$$ select exists(select 1 from public."Pet" where id=p_pet_id and "ownerId"=public.current_client_id()) $$;
create or replace function public.generate_reminders() returns jsonb
language sql security definer set search_path=public,pg_temp as
$$ select '{"customer":true}'::jsonb $$;
revoke all on function public.generate_reminders() from public, anon, authenticated;
create or replace function public.reschedule_appointment(p_appointment_id text, p_new_start timestamp without time zone)
returns jsonb language sql security definer set search_path=public,pg_temp as
$$ select '{"mobile":true}'::jsonb $$;
create or replace function public.book_appointment(p_pet_id text, p_service_id text, p_staff_id text,
  p_start timestamp without time zone, p_sick_pet boolean, p_grooming_intake jsonb,
  p_triage_summary text, p_idempotency_key text)
returns jsonb language sql security definer set search_path=public,pg_temp as
$$ select '{"mobile":true}'::jsonb $$;
grant execute on function public.current_client_id(), public.owns_pet(text),
  public.reschedule_appointment(text,timestamp), public.book_appointment(text,text,text,timestamp,boolean,jsonb,text,text)
  to authenticated;

grant SELECT on public."AllergyFlag" to authenticated;
grant SELECT on public."Announcement" to authenticated;
grant SELECT on public."Appointment" to authenticated;
grant SELECT on public."Branch" to authenticated;
grant SELECT, UPDATE on public."Client" to authenticated;
grant SELECT, UPDATE on public."CustomerNotification" to authenticated;
grant INSERT, SELECT on public."Feedback" to authenticated;
grant SELECT on public."HelpEntry" to authenticated;
grant SELECT on public."Invoice" to authenticated;
grant SELECT on public."LabResult" to authenticated;
grant SELECT on public."Offer" to authenticated;
grant SELECT on public."Order" to authenticated;
grant SELECT on public."OrderLine" to authenticated;
grant INSERT, SELECT, UPDATE on public."Pet" to authenticated;
grant SELECT on public."Prescription" to authenticated;
grant SELECT on public."Product" to authenticated;
grant SELECT on public."RecurringRule" to authenticated;
grant DELETE, INSERT, SELECT, UPDATE on public."Reminder" to authenticated;
grant SELECT on public."Service" to authenticated;
grant SELECT on public."StaffPresence" to authenticated;
grant INSERT, SELECT on public."Thread" to authenticated;
grant INSERT, SELECT on public."ThreadMessage" to authenticated;
grant SELECT on public."TimelineEntry" to authenticated;
grant SELECT on public."TriageCase" to authenticated;
grant SELECT on public."Vaccination" to authenticated;
grant SELECT on public."VisitNote" to authenticated;
grant SELECT on public."WaitingEntry" to authenticated;
grant SELECT on public."WeightEntry" to authenticated;
grant select on public."Branch", public."ClinicSettings" to authenticated;
grant update (name, address, phone) on public."Client" to authenticated;
create policy allergy_owner_read on public."AllergyFlag" for select to authenticated using (owns_pet("petId"));
create policy announcement_customer_read on public."Announcement" for select to authenticated using (((status = 'SENT'::"AnnouncementStatus") AND (audience = ANY (ARRAY['ALL'::"AnnouncementAudience", 'APP_USERS'::"AnnouncementAudience"]))));
create policy appt_owner_read on public."Appointment" for select to authenticated using ((owns_pet("petId") OR ("bookedByClientId" = current_client_id())));
create policy branch_customer_read on public."Branch" for select to authenticated using (true);
create policy client_self_read on public."Client" for select to authenticated using ((id = current_client_id()));
create policy client_self_update on public."Client" for update to authenticated using ((id = current_client_id())) with check (((id = current_client_id()) AND (length(TRIM(BOTH FROM name)) > 0)));
create policy custnotif_owner_mark_read on public."CustomerNotification" for update to authenticated using (("clientId" = current_client_id())) with check (("clientId" = current_client_id()));
create policy custnotif_owner_read on public."CustomerNotification" for select to authenticated using (("clientId" = current_client_id()));
create policy feedback_owner_insert on public."Feedback" for insert to authenticated with check ((("ownerId" = current_client_id()) AND ((rating >= 1) AND (rating <= 5))));
create policy feedback_owner_read on public."Feedback" for select to authenticated using (("ownerId" = current_client_id()));
create policy help_customer_read on public."HelpEntry" for select to authenticated using ((active = true));
create policy invoice_owner_read on public."Invoice" for select to authenticated using (("ownerId" = current_client_id()));
create policy lab_owner_read on public."LabResult" for select to authenticated using ((owns_pet("petId") AND ("releasedAt" IS NOT NULL)));
create policy offer_customer_read on public."Offer" for select to authenticated using (((active = true) AND (("startsAt" IS NULL) OR ("startsAt" <= now())) AND (("endsAt" IS NULL) OR ("endsAt" > now()))));
create policy order_owner_read on public."Order" for select to authenticated using (("clientId" = current_client_id()));
create policy orderline_owner_read on public."OrderLine" for select to authenticated using ((EXISTS ( SELECT 1
   FROM "Order" o
  WHERE ((o.id = "OrderLine"."orderId") AND (o."clientId" = current_client_id())))));
create policy pet_owner_insert on public."Pet" for insert to authenticated with check (("ownerId" = current_client_id()));
create policy pet_owner_read on public."Pet" for select to authenticated using (("ownerId" = current_client_id()));
create policy pet_owner_update on public."Pet" for update to authenticated using (("ownerId" = current_client_id())) with check (("ownerId" = current_client_id()));
create policy prescription_owner_read on public."Prescription" for select to authenticated using ((("clientId" = current_client_id()) OR owns_pet("petId")));
create policy product_customer_read on public."Product" for select to authenticated using (("customerVisible" = true));
create policy recurring_owner_read on public."RecurringRule" for select to authenticated using (owns_pet("petId"));
create policy reminder_custom_delete on public."Reminder" for delete to authenticated using ((owns_pet("petId") AND ((type)::text = 'CUSTOM'::text) AND (source IS NULL)));
create policy reminder_custom_insert on public."Reminder" for insert to authenticated with check ((owns_pet("petId") AND ((type)::text = 'CUSTOM'::text) AND (source IS NULL) AND (status = 'PENDING'::"ReminderStatus") AND ("dueAtTs" IS NOT NULL) AND (length(TRIM(BOTH FROM label)) > 0)));
create policy reminder_custom_update on public."Reminder" for update to authenticated using ((owns_pet("petId") AND ((type)::text = 'CUSTOM'::text) AND (source IS NULL))) with check ((owns_pet("petId") AND ((type)::text = 'CUSTOM'::text) AND (source IS NULL) AND (status = ANY (ARRAY['PENDING'::"ReminderStatus", 'DISMISSED'::"ReminderStatus"])) AND ("dueAtTs" IS NOT NULL) AND (length(TRIM(BOTH FROM label)) > 0)));
create policy reminder_owner_dismiss on public."Reminder" for update to authenticated using ((owns_pet("petId") AND (source IS NOT NULL))) with check ((owns_pet("petId") AND (source IS NOT NULL) AND (status = 'DISMISSED'::"ReminderStatus")));
create policy reminder_owner_read on public."Reminder" for select to authenticated using (owns_pet("petId"));
create policy service_customer_read on public."Service" for select to authenticated using ((active = true));
create policy presence_customer_read on public."StaffPresence" for select to authenticated using (true);
create policy thread_owner_insert on public."Thread" for insert to authenticated with check ((("clientId" = current_client_id()) AND (unread = false)));
create policy thread_owner_read on public."Thread" for select to authenticated using (("clientId" = current_client_id()));
create policy msg_customer_insert on public."ThreadMessage" for insert to authenticated with check (((author = 'CUSTOMER'::"ChatAuthor") AND ("authorClientId" = current_client_id()) AND (kind = 'TEXT'::"ChatKind") AND (EXISTS ( SELECT 1
   FROM "Thread" t
  WHERE ((t.id = "ThreadMessage"."threadId") AND (t."clientId" = current_client_id()))))));
create policy msg_owner_read on public."ThreadMessage" for select to authenticated using ((EXISTS ( SELECT 1
   FROM "Thread" t
  WHERE ((t.id = "ThreadMessage"."threadId") AND (t."clientId" = current_client_id())))));
create policy timeline_owner_read on public."TimelineEntry" for select to authenticated using ((owns_pet("petId") AND ("releasedAt" IS NOT NULL)));
create policy triage_owner_read on public."TriageCase" for select to authenticated using ((("clientId" = current_client_id()) OR owns_pet("petId")));
create policy vaccination_owner_read on public."Vaccination" for select to authenticated using (owns_pet("petId"));
create policy visitnote_owner_read on public."VisitNote" for select to authenticated using ((owns_pet("petId") AND ("releasedAt" IS NOT NULL)));
create policy waiting_owner_read on public."WaitingEntry" for select to authenticated using ((EXISTS ( SELECT 1
   FROM "Appointment" a
  WHERE ((a.id = "WaitingEntry"."appointmentId") AND owns_pet(a."petId")))));
create policy weight_owner_read on public."WeightEntry" for select to authenticated using (owns_pet("petId"));

create view public.customer_clinic_settings as
  select id,"clinicName","clinicPhone","clinicAddress","clinicHours","slotMinutes",
         "reminderLeadHours","operatingHours","bookingHorizonDays",
         "ownerChangeWindowHours","reservationHoldHours" from public."ClinicSettings";
grant select on public.customer_clinic_settings to authenticated;

-- Mobile contract pieces migrations 15-18 build on (real semantics
-- observed in staging 2026-12-31; bodies faithful, not stubs).
create or replace function public.notify_customer(
  p_client_id text, p_kind text, p_params jsonb, p_route text,
  p_source_ref text)
returns void language sql security definer
set search_path = public, pg_temp as $$
  insert into public."CustomerNotification"
    ("clientId", kind, params, route, "sourceRef")
  values (p_client_id, p_kind, coalesce(p_params, '{}'::jsonb),
          p_route, p_source_ref)
  on conflict ("sourceRef") do nothing
$$;
revoke all on function public.notify_customer(text,text,jsonb,text,text)
  from public, anon, authenticated;
create or replace function public.trg_notify_record()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_client text;
begin
  if new."releasedAt" is not null and old."releasedAt" is null then
    select "ownerId" into v_client from public."Pet"
     where id = new."petId";
    if v_client is not null then
      perform public.notify_customer(v_client, 'record',
        jsonb_build_object('visitNoteId', new.id, 'petId', new."petId"),
        '/pets/' || new."petId" || '/records',
        'visitnote:' || new.id);
    end if;
  end if;
  return new;
end $$;
create trigger notify_record after update on public."VisitNote"
  for each row execute function public.trg_notify_record();
create or replace function public.expire_reservations()
returns integer language sql security definer
set search_path = public, pg_temp as $$ select 0 $$;
revoke all on function public.expire_reservations()
  from public, anon, authenticated;
create or replace function public.staff_heartbeat(p_user_id text)
returns void language sql security definer
set search_path = public, pg_temp as $$
  insert into public."StaffPresence" ("userId", "lastSeenAt")
  values (p_user_id, now())
  on conflict ("userId") do update set "lastSeenAt" = now()
$$;
revoke all on function public.staff_heartbeat(text)
  from public, anon, authenticated;
create or replace function public.clinic_online()
returns boolean language sql stable security definer
set search_path = public, pg_temp as $$
  select exists (select 1 from public."StaffPresence"
                 where "lastSeenAt" > now() - interval '2 minutes')
$$;
alter table public."Product" add column if not exists icon text;
create view public.customer_products as
  select id, name, "priceCentavos", stock, restricted, need,
         category, "photoUrl", description, tagline, species, icon,
         "sortOrder"
  from public."Product" where "customerVisible" = true;
grant select on public.customer_products to authenticated;
create view public.customer_staff_directory as
  select id, name, "clinicalRole", initials, "photoUrl", focus,
         years, bio
  from public."User"
  where status = 'ACTIVE' and id <> 'carepaws-superadmin';
grant select on public.customer_staff_directory to authenticated;
