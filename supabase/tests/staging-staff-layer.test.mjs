// Staging staff-layer proof harness — real Postgres via PGlite (WASM).
// Applies a staging-shaped fixture (customer/mobile contract), then the
// additive staff-layer migrations in ../migrations, and asserts:
//   * migrations apply cleanly on the staging shape
//   * PRIMARY TEST: staff draft announcement is invisible to a mobile
//     customer session; after send (APP_USERS) it is visible; undo
//     hides it again; the pre-existing SENT announcement stays visible
//   * customer contract preserved: announcement_customer_read policy,
//     generate_reminders() customer function, mobile
//     reschedule_appointment overload, Client column grants,
//     Reminder DELETE grant, own-pet read
//   * staff bootstrap() works against staging-shaped data and maps
//     Order.method CASH -> Cash, ClinicSettings id 'settings'
// Run: node supabase/tests/staging-staff-layer.test.mjs
// (needs @electric-sql/pglite; resolved from carepaws-dashboard)
import { readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
let PGlite;
try {
  ({ PGlite } = await import('@electric-sql/pglite'));
} catch {
  const fallback = join(here, '..', '..', '..', 'carepaws-dashboard',
    'node_modules', '@electric-sql', 'pglite', 'dist', 'index.js');
  ({ PGlite } = await import(pathToFileURL(fallback).href));
}

const db = new PGlite();
let pass = 0, fail = 0;
const ok = (cond, label) => {
  if (cond) pass++; else { fail++; console.log('FAIL', label); }
};

await db.exec(readFileSync(join(here, 'staging-fixture.sql'), 'utf8'));
ok(true, 'staging fixture applies');

const ADMIN = '22222222-2222-2222-2222-222222222222';
const DOCTOR = '33333333-3333-3333-3333-333333333333';
const CUSTOMER = '99999999-9999-9999-9999-999999999999';

await db.exec(`
  insert into auth.users values
    ('${ADMIN}','admin@staging.test'), ('${DOCTOR}','doctor@staging.test'),
    ('${CUSTOMER}','owner@staging.test');
  insert into public."ClinicSettings"
    (id,"clinicName","clinicPhone","clinicAddress","clinicHours","slotMinutes",
     "reminderLeadHours","notifBookingRequests","notifTriageAlerts",
     "notifPickupReady",appearance,"createdAt","updatedAt")
    values ('settings','Petcare Veterinary Clinic','123','Urdaneta','9-5',30,24,
            true,true,true,'system',now(),now());
  insert into public."Service" (id,name,kind,"durationMinutes","priceCentavos","staffRole",grooming,routine,active,"sortOrder","createdAt","updatedAt") values
    ('svc-check','Health Checkup','CLINICAL',30,65000,'VET',false,true,true,0,now(),now()),
    ('svc-groom','Grooming','GROOMING',60,80000,'GROOMER',true,false,true,0,now(),now());
  insert into public."User" (id,email,"passwordHash",name,role,"clinicalRole",status,"createdAt","updatedAt") values
    ('legacy-admin','admin@staging.test','x','Admin','ADMIN',null,'ACTIVE',now(),now()),
    ('legacy-doctor','doctor@staging.test','x','Doctor','DOCTOR','VET','ACTIVE',now(),now()),
    ('legacy-staff','staff@staging.test','x','Staff','STAFF_GROOMER','GROOMER','ACTIVE',now(),now());
  insert into public."Client" (id,name,phone,"phoneDigits","authUserId","customerId","joinedAt","createdAt","updatedAt")
    values ('c1','Maria Owner','0917','63917','${CUSTOMER}','cust-1',now(),now(),now());
  insert into public."Pet" (id,name,species,breed,sex,"birthDate","ownerId","ownerName","createdAt","updatedAt")
    values ('p1','Biscuit','DOG','Aspin','M',now(),'c1','Maria Owner',now(),now());
  insert into public."Announcement" (id,title,body,audience,status,"createdAt","updatedAt")
    values ('ann-existing','Welcome','Existing sent announcement','APP_USERS','SENT',now(),now());
  insert into public."Product" (id,name,"priceCentavos",stock,restricted,need,category,"customerVisible","createdAt","updatedAt")
    values ('prod1','Dog Food',50000,10,false,'food','food',true,now(),now());
  insert into public."Order" (id,"placedAt",status,"pickupCode",method,"clientId","cancelRestocked","createdAt","updatedAt")
    values ('ord1',now(),'PENDING_PAYMENT','PC-0001','CASH','c1',false,now(),now());
`);

async function as(role, uid, sql) {
  await db.exec(`set role ${role}; set test.uid = '${uid ?? ''}';`);
  try { const r = await db.query(sql); return { rows: r.rows }; }
  catch (e) { return { error: e.message }; }
  finally { await db.exec(`reset role; set test.uid = '';`); }
}
const titles = async (uid) => {
  const r = await as('authenticated', uid,
    `select title from public."Announcement" order by title`);
  return r.rows?.map((x) => x.title);
};

// Pre-migration mobile baseline
ok(JSON.stringify(await titles(CUSTOMER)) === '["Welcome"]',
  'pre-migration customer sees existing SENT announcement');
ok((await as('authenticated', CUSTOMER,
  `select id from public."Pet"`)).rows.length === 1,
  'pre-migration customer sees own pet');

// Apply staff-layer migrations 00..11 in order (12 is optional realtime)
const migDir = join(here, '..', 'migrations');
for (const f of readdirSync(migDir).sort()) {
  if (f.includes('_12_optional_')) continue;
  await db.exec(readFileSync(join(migDir, f), 'utf8'));
  ok(true, `applies ${f}`);
}
// Optional realtime file must be a safe no-op without the publication
await db.exec(readFileSync(join(migDir,
  '20270101001200_staging_12_optional_realtime_announcement.sql'), 'utf8'));
ok(true, 'optional realtime migration is a guarded no-op locally');

// Provision staff profiles (service_role path, as in checklist)
await db.exec(`
  select public.provision_profile('${ADMIN}','admin@staging.test','Admin',
    'ADMIN', null, 'ACTIVE', 'legacy-admin');
  select public.provision_profile('${DOCTOR}','doctor@staging.test','Doctor',
    'DOCTOR', 'vet', 'ACTIVE', 'legacy-doctor');
`);
ok(true, 'staff profiles provisioned');

// Customer contract preserved
const pol = await db.query(
  `select policyname from pg_policies where tablename='Announcement' order by 1`);
ok(JSON.stringify(pol.rows.map((r) => r.policyname)) ===
   '["announcement_customer_read","rls_select_announcement"]',
  'announcement_customer_read kept alongside staff policy');
ok(JSON.stringify(await titles(CUSTOMER)) === '["Welcome"]',
  'post-migration customer still sees existing announcement');
ok((await as('authenticated', CUSTOMER,
  `select id from public."Pet"`)).rows.length === 1,
  'post-migration customer still sees own pet');
ok((await as('authenticated', CUSTOMER,
  `select public.can('announcements') as v`)).rows[0].v === false,
  'customer has no staff capability');
const custGen = await db.query(`select public.generate_reminders() as v`);
ok(custGen.rows[0].v.customer === true,
  'customer generate_reminders() untouched (not replaced)');
const mobileResched = await as('authenticated', CUSTOMER,
  `select public.reschedule_appointment('a1', now()::timestamp) as v`);
ok(mobileResched.rows?.[0]?.v?.mobile === true,
  'mobile reschedule_appointment overload intact');
const colGrant = await db.query(
  `select count(*)::int n from information_schema.role_column_grants
   where table_name='Client' and grantee='authenticated'
     and privilege_type='UPDATE' and column_name='name'`);
ok(colGrant.rows[0].n === 1, 'Client column UPDATE grant preserved');
const remGrant = await db.query(
  `select count(*)::int n from information_schema.role_table_grants
   where table_name='Reminder' and grantee='authenticated'
     and privilege_type='DELETE'`);
ok(remGrant.rows[0].n === 1, 'Reminder DELETE grant preserved');
const svcRole = await db.query(
  `select id, role::text role from public."Service" order by id`);
ok(JSON.stringify(svcRole.rows) ===
   '[{"id":"svc-check","role":"VET"},{"id":"svc-groom","role":"GROOMER"}]',
  'Service.role backfilled from staffRole');
const branch = await db.query(`select count(*)::int n from public."Branch"`);
ok(branch.rows[0].n === 1, 'Branch seeded from ClinicSettings');

// PRIMARY TEST: staff announcement -> mobile visibility
const draft = await as('authenticated', ADMIN,
  `select public.save_announcement_draft(
     '{"title":"Holiday hours","body":"Closed Dec 25","audience":"app-users","channel":"in-app"}'::jsonb) as v`);
ok(!draft.error, 'staff saves announcement draft' + (draft.error ?? ''));
const draftId = draft.rows[0].v.id;
ok(draft.rows[0].v.status === 'draft' || draft.rows[0].v.status === 'DRAFT',
  'draft status recorded');
ok(JSON.stringify(await titles(CUSTOMER)) === '["Welcome"]',
  'draft NOT visible to mobile customer');
ok((await titles(ADMIN)).includes('Holiday hours'),
  'draft visible to staff');
const sent = await as('authenticated', ADMIN,
  `select public.send_announcement('${draftId}') as v`);
ok(!sent.error, 'staff sends announcement' + (sent.error ?? ''));
ok(JSON.stringify(await titles(CUSTOMER)) ===
   '["Holiday hours","Welcome"]',
  'SENT APP_USERS announcement visible to mobile customer');
const row = await db.query(
  `select status::text status, audience::text audience,
          channel::text channel, "sentAt" is not null as sent_at,
          "audienceCount" from public."Announcement" where id='${draftId}'`);
ok(row.rows[0].status === 'SENT' && row.rows[0].audience === 'APP_USERS' &&
   row.rows[0].channel === 'IN_APP' && row.rows[0].sent_at === true,
  'sent row shape matches mobile policy (SENT/APP_USERS/channel/sentAt)');
const undo = await as('authenticated', ADMIN,
  `select public.undo_send_announcement('${draftId}') as v`);
ok(!undo.error, 'staff undoes send');
ok(JSON.stringify(await titles(CUSTOMER)) === '["Welcome"]',
  'undo removes announcement from mobile view');
const del = await as('authenticated', ADMIN,
  `select public.delete_announcement('${draftId}') as v`);
ok(!del.error, 'staff deletes draft announcement');
ok(!(await titles(ADMIN)).includes('Holiday hours'),
  'deleted announcement gone for staff too');
// Customer cannot use staff RPCs
const custRpc = await as('authenticated', CUSTOMER,
  `select public.save_announcement_draft(
     '{"title":"x","body":"y","audience":"all"}'::jsonb) as v`);
ok(!!custRpc.error, 'customer blocked from staff announcement RPC');

// Staff bootstrap against staging shape
const boot = await as('authenticated', ADMIN, `select public.bootstrap() as v`);
ok(!boot.error, 'bootstrap() runs for staff' + (boot.error ?? ''));
const b = boot.rows[0].v;
ok(b.settings?.clinic?.name === 'Petcare Veterinary Clinic',
  'bootstrap reads ClinicSettings id=settings');
ok(Array.isArray(b.branches) && b.branches.length === 1,
  'bootstrap returns seeded branch');
ok(b.orders?.[0]?.method === 'Cash',
  'bootstrap maps Order.method CASH -> Cash');
ok(b.announcements?.some((a) => a.title === 'Welcome'),
  'bootstrap includes existing announcement');
ok(b.clients?.some((c) => c.name === 'Maria Owner'),
  'bootstrap includes mobile client');
const custBoot = await as('authenticated', CUSTOMER,
  `select public.bootstrap() as v`);
ok(!!custBoot.error, 'customer blocked from staff bootstrap');

// Order payment enum write path
const pay = await as('authenticated', ADMIN,
  `select public.record_order_payment('ord1', '{"method":"gcash"}'::jsonb) as v`);
ok(!pay.error, 'record_order_payment writes enum method' + (pay.error ?? ''));
ok(pay.rows[0].v.order.method === 'GCash',
  'order JSON maps GCASH -> GCash');
const ordRow = await db.query(
  `select method::text method, status::text status from public."Order" where id='ord1'`);
ok(ordRow.rows[0].method === 'GCASH' && ordRow.rows[0].status === 'PAID',
  'order row stores enum label GCASH');

// Staff reminders under the new name (rate-limited wrapper)
const staffGen = await as('authenticated', ADMIN,
  `select public.staff_generate_reminders() as v`);
ok(!staffGen.error && typeof staffGen.rows[0].v.createdCount === 'number',
  'staff_generate_reminders runs under renamed RPC' + (staffGen.error ?? ''));

// Invoice status enum conversion
const inv = await db.query(
  `select data_type, udt_name from information_schema.columns
   where table_name='Invoice' and column_name='status'`);
ok(inv.rows[0].udt_name === 'InvoiceStatus',
  'Invoice.status converted to InvoiceStatus enum');


// Base-gap migration is safely re-runnable (guards everywhere)
await db.exec(readFileSync(join(migDir,
  '20270101000100_staging_01_base_schema_gap.sql'), 'utf8'));
ok(true, 'base-gap migration re-applies idempotently');
ok((await db.query(`select count(*)::int n from public."Branch"`)).rows[0].n === 1,
  'branch seed does not duplicate on re-run');

// Anon sees nothing
ok(!!(await as('anon', null, `select * from public."Announcement"`)).error,
  'anon denied Announcement');

// Website-created service syncs mobile kind/grooming/staffRole
const svc = await as('authenticated', ADMIN,
  `select public.create_service(
     '{"name":"Nail Trim","durationMinutes":15,"priceCentavos":30000,"role":"groomer"}'::jsonb) as v`);
ok(!svc.error, 'staff creates service' + (svc.error ?? ''));
const svcRow = await db.query(
  `select kind::text kind, grooming, "staffRole", role::text role
   from public."Service" where name='Nail Trim'`);
ok(svcRow.rows[0].kind === 'GROOMING' && svcRow.rows[0].grooming === true &&
   svcRow.rows[0].staffRole === 'GROOMER' && svcRow.rows[0].role === 'GROOMER',
  'new service carries mobile kind/grooming/staffRole');

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
