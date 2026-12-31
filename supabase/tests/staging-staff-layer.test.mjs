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

// Announcement -> mobile notification fan-out (migration 13)
const CUSTOMER2 = '88888888-8888-8888-8888-888888888888';
const DISABLED = '77777777-7777-7777-7777-777777777777';
await db.exec(`
  insert into auth.users values
    ('${CUSTOMER2}','owner2@staging.test'),
    ('${DISABLED}','disabled@staging.test');
  insert into public."Client"
    (id,name,phone,"phoneDigits","authUserId","customerId","joinedAt",
     "createdAt","updatedAt","disabledAt")
    values
    ('c2','Jose Owner','0918','63918','${CUSTOMER2}','cust-2',now(),now(),now(),null),
    ('c3','No App','0919','63919',null,null,now(),now(),now(),null),
    ('c4','Disabled Owner','0920','63920','${DISABLED}','cust-4',now(),now(),now(),now());
`);
const notifCount = async (annId) => (await db.query(
  `select count(*)::int n from public."CustomerNotification"
    where kind='announcement' and params->>'announcementId'='${annId}'`
)).rows[0].n;
const notifClients = async (annId) => (await db.query(
  `select "clientId" from public."CustomerNotification"
    where kind='announcement' and params->>'announcementId'='${annId}'
    order by "clientId"`)).rows.map((r) => r.clientId);

// Backfill: pre-existing SENT APP_USERS announcement (ann-existing)
// fanned out at migration time, when only c1 was deliverable.
ok(await notifCount('ann-existing') === 1 &&
   JSON.stringify(await notifClients('ann-existing')) === '["c1"]',
  'backfill creates notification for existing SENT announcement');
const backfillRow = await db.query(
  `select route, "sourceRef", params from public."CustomerNotification"
    where params->>'announcementId'='ann-existing'`);
ok(backfillRow.rows[0].route === '/announcements' &&
   backfillRow.rows[0].sourceRef === 'announcement:ann-existing:c1' &&
   backfillRow.rows[0].params.title === 'Welcome' &&
   backfillRow.rows[0].params.label === 'Welcome',
  'backfill row shape (route/sourceRef/params)');

// Draft + scheduled create nothing; send ALL -> deliverable clients only
const fanDraft = await as('authenticated', ADMIN,
  `select public.save_announcement_draft(
     '{"title":"Fanout test","body":"Hello app","audience":"all","channel":"in-app"}'::jsonb) as v`);
const fanId = fanDraft.rows[0].v.id;
ok(await notifCount(fanId) === 0, 'draft creates no notifications');
await as('authenticated', ADMIN,
  `select public.schedule_announcement('${fanId}',
     '{"at":"2027-01-02T09:00"}'::jsonb) as v`);
ok(await notifCount(fanId) === 0, 'scheduled creates no notifications');
await as('authenticated', ADMIN,
  `select public.unschedule_announcement('${fanId}') as v`);
await as('authenticated', ADMIN,
  `select public.send_announcement('${fanId}') as v`);
ok(JSON.stringify(await notifClients(fanId)) === '["c1","c2"]',
  'send ALL notifies deliverable clients only (no-auth/disabled excluded)');
// Own-only visibility through RLS
const ownNotif = await as('authenticated', CUSTOMER,
  `select params->>'title' title from public."CustomerNotification"
    where kind='announcement' and params->>'announcementId'='${fanId}'`);
ok(ownNotif.rows.length === 1 && ownNotif.rows[0].title === 'Fanout test',
  'customer reads own announcement notification');
const otherNotif = await as('authenticated', CUSTOMER,
  `select id from public."CustomerNotification" where "clientId"='c2'`);
ok(otherNotif.rows.length === 0,
  'customer cannot read another client notification');
// Dedupe + params refresh on edit while SENT, readAt preserved
await db.exec(`update public."CustomerNotification" set "readAt"=now()
  where params->>'announcementId'='${fanId}' and "clientId"='c1'`);
await db.exec(`update public."Announcement" set title='Fanout test v2'
  where id='${fanId}'`);
ok(await notifCount(fanId) === 2, 're-trigger does not duplicate rows');
const edited = await db.query(
  `select params->>'title' title, "readAt" is not null as was_read
     from public."CustomerNotification"
    where params->>'announcementId'='${fanId}' and "clientId"='c1'`);
ok(edited.rows[0].title === 'Fanout test v2' && edited.rows[0].was_read,
  'edit while SENT refreshes params, preserves readAt');
// Undo removes, re-send recreates fresh, delete removes
await as('authenticated', ADMIN,
  `select public.undo_send_announcement('${fanId}') as v`);
ok(await notifCount(fanId) === 0, 'undo removes fan-out rows');
await as('authenticated', ADMIN,
  `select public.send_announcement('${fanId}') as v`);
ok(await notifCount(fanId) === 2, 're-send recreates fan-out rows');
await db.exec(`delete from public."Announcement" where id='${fanId}'`);
ok(await notifCount(fanId) === 0, 'delete removes fan-out rows');
// APP_USERS = app-account holders (deliverable set)
const appDraft = await as('authenticated', ADMIN,
  `select public.save_announcement_draft(
     '{"title":"App only","body":"For app users","audience":"app-users","channel":"in-app"}'::jsonb) as v`);
const appId = appDraft.rows[0].v.id;
await as('authenticated', ADMIN,
  `select public.send_announcement('${appId}') as v`);
ok(JSON.stringify(await notifClients(appId)) === '["c1","c2"]',
  'send APP_USERS notifies app-account clients');
await as('authenticated', ADMIN,
  `select public.undo_send_announcement('${appId}') as v`);
await as('authenticated', ADMIN,
  `select public.delete_announcement('${appId}') as v`);
// AWAITING_PICKUP mirrors audience-count logic (READY_FOR_PICKUP orders)
await db.exec(`update public."Order" set status='READY_FOR_PICKUP'
  where id='ord1'`);
const pickDraft = await as('authenticated', ADMIN,
  `select public.save_announcement_draft(
     '{"title":"Pickup ready","body":"Come get it","audience":"awaiting-pickup","channel":"in-app"}'::jsonb) as v`);
const pickId = pickDraft.rows[0].v.id;
await as('authenticated', ADMIN,
  `select public.send_announcement('${pickId}') as v`);
ok(JSON.stringify(await notifClients(pickId)) === '["c1"]',
  'send AWAITING_PICKUP notifies pickup clients only');
await as('authenticated', ADMIN,
  `select public.undo_send_announcement('${pickId}') as v`);
await as('authenticated', ADMIN,
  `select public.delete_announcement('${pickId}') as v`);
// Non-IN_APP channel sends without mobile notifications
const smsDraft = await as('authenticated', ADMIN,
  `select public.save_announcement_draft(
     '{"title":"SMS only","body":"Text blast","audience":"all","channel":"sms"}'::jsonb) as v`);
const smsId = smsDraft.rows[0].v.id;
await as('authenticated', ADMIN,
  `select public.send_announcement('${smsId}') as v`);
ok(await notifCount(smsId) === 0,
  'non-IN_APP channel creates no mobile notifications');
await as('authenticated', ADMIN,
  `select public.undo_send_announcement('${smsId}') as v`);
await as('authenticated', ADMIN,
  `select public.delete_announcement('${smsId}') as v`);

// Product.need normalization (migration 14): website sends legacy
// capitalized labels, staging mobile constraint wants lowercase.
// Lester's exact failing input first.
const lester = await as('authenticated', ADMIN,
  `select public.add_product(
     '{"name":"Lester","need":"Food","category":"food","price":150,"stock":10,"expiry":"2027-12-15"}'::jsonb) as v`);
ok(!lester.error && lester.rows[0].v.ok !== false,
  'add_product Lester/Food succeeds' + (lester.error ?? ''));
const lesterId = lester.rows[0].v.product.id;
const lesterRow = await db.query(
  `select need, category, "priceCentavos", stock, "customerVisible"
     from public."Product" where id='${lesterId}'`);
ok(lesterRow.rows[0].need === 'food' &&
   lesterRow.rows[0].category === 'food' &&
   lesterRow.rows[0].priceCentavos === 15000 &&
   lesterRow.rows[0].stock === 10,
  'stored need normalized to food, category/price/stock intact');
ok(lester.rows[0].v.product.need === 'Food',
  '_product_json maps need back to legacy label Food');
const lesterBatch = await db.query(
  `select expiry, qty from public."ProductBatch"
    where "productId"='${lesterId}'`);
ok(lesterBatch.rows.length === 1 &&
   String(lesterBatch.rows[0].expiry).startsWith('2027-12-15') &&
   lesterBatch.rows[0].qty === 10,
  'expiry batch created for Lester product');
// Every website label mapping via add_product
for (const [label, stored] of [
  ['Medicine', 'medicine'], ['Grooming', 'grooming'],
  ['Toys', 'toy'], ['Accessories', 'accessory'],
  ['Toy', 'toy'], ['Accessory', 'accessory'],
  [' FOOD ', 'food'], ['all', 'all'], ['Whatever', 'all'],
]) {
  const r = await as('authenticated', ADMIN,
    `select public.add_product(
       '{"name":"Map ${label}","need":"${label}","category":"food","price":10,"stock":1}'::jsonb) as v`);
  const row = await db.query(
    `select need from public."Product" where id='${r.rows[0].v.product.id}'`);
  ok(!r.error && row.rows[0].need === stored,
    `add_product need '${label}' stored as '${stored}'`);
}
// update_product path likewise
const upd = await as('authenticated', ADMIN,
  `select public.update_product('${lesterId}',
     '{"need":"Toys","category":"toys"}'::jsonb) as v`);
ok(!upd.error && upd.rows[0].v.product.need === 'Toys',
  'update_product Toys succeeds, label echoed' + (upd.error ?? ''));
ok((await db.query(
  `select need from public."Product" where id='${lesterId}'`
)).rows[0].need === 'toy', 'update_product stored need toy');
const updUnknown = await as('authenticated', ADMIN,
  `select public.update_product('${lesterId}',
     '{"need":"Bogus"}'::jsonb) as v`);
ok(!updUnknown.error && (await db.query(
  `select need from public."Product" where id='${lesterId}'`
)).rows[0].need === 'all', 'update_product unknown need stored as all');
// Direct SQL write path also normalized by trigger
await db.exec(`insert into public."Product"
  (id,name,"priceCentavos",stock,restricted,need,category,"createdAt","updatedAt")
  values ('prod-direct','Direct',100,1,false,'Grooming','shampoo & grooming',now(),now())`);
ok((await db.query(
  `select need from public."Product" where id='prod-direct'`
)).rows[0].need === 'grooming', 'direct insert need normalized by trigger');

// ---- Migration 15: mobile -> staff notifications -------------------
// Simulate mobile writes: postgres role (RPC definer path) with the
// customer's auth.uid() present, exactly as book_appointment /
// reserve_order / chat inserts run.
async function asUid(uid, sql) {
  await db.exec(`set test.uid = '${uid}';`);
  try { const r = await db.query(sql); return { rows: r.rows }; }
  catch (e) { return { error: e.message }; }
  finally { await db.exec(`set test.uid = '';`); }
}
const clinicNotif = async (dedupe) => (await db.query(
  `select kind::text kind, title, href, urgent, "recipientRole"::text rr
     from public."ClinicNotification" where "dedupeKey"='${dedupe}'`)).rows;

await asUid(CUSTOMER, `insert into public."Appointment"
  (id,"petId","serviceId","serviceName","serviceKind","staffId",start,
   "durationMinutes",status,price,"sickPet","bookedByClientId",
   "createdAt","updatedAt")
  values ('appt-mobile','p1','svc-check','Health Checkup','CLINICAL',
   'legacy-doctor', now()+interval '2 days',30,'REQUEST_PENDING',650,
   false,'c1',now(),now())`);
let cn = await clinicNotif('mobile-booking:appt-mobile');
ok(cn.length === 1 && cn[0].kind === 'BOOKING' && cn[0].href === '/bookings'
   && cn[0].title.includes('Biscuit'),
  'mobile booking creates staff BOOKING bell');
// dedupe: re-fire update with same dedupe via cancel+cancel
await asUid(CUSTOMER, `update public."Appointment"
  set status='CANCELLED' where id='appt-mobile'`);
cn = await clinicNotif('mobile-booking-cancelled:appt-mobile');
ok(cn.length === 1, 'customer cancel creates staff bell');
await asUid(CUSTOMER, `update public."Appointment"
  set status='CANCELLED' where id='appt-mobile'`);
ok((await clinicNotif('mobile-booking-cancelled:appt-mobile')).length === 1,
  'cancel bell deduped');
// reschedule
await asUid(CUSTOMER, `insert into public."Appointment"
  (id,"petId","serviceId","serviceName","serviceKind","staffId",start,
   "durationMinutes",status,price,"sickPet","bookedByClientId",
   "createdAt","updatedAt")
  values ('appt-mobile2','p1','svc-groom','Grooming','GROOMING',
   'legacy-staff', now()+interval '3 days',60,'BOOKED',800,
   false,'c1',now(),now())`);
cn = await clinicNotif('mobile-booking:appt-mobile2');
ok(cn.length === 1 && cn[0].rr === 'STAFF_GROOMER',
  'grooming booking bell addressed to STAFF_GROOMER');
await asUid(CUSTOMER, `update public."Appointment"
  set start=start+interval '1 day' where id='appt-mobile2'`);
ok((await db.query(`select count(*)::int n from public."ClinicNotification"
  where event='mobile-booking-rescheduled' and "sourceRef"='appointment:appt-mobile2'`)).rows[0].n === 1,
  'customer reschedule creates staff bell');
// staff action does NOT echo as mobile event
await asUid(ADMIN, `update public."Appointment"
  set status='CANCELLED' where id='appt-mobile2'`);
ok((await clinicNotif('mobile-booking-cancelled:appt-mobile2')).length === 0,
  'staff cancel creates no mobile bell');
// reservation
await asUid(CUSTOMER, `insert into public."Order"
  (id,"placedAt",status,"pickupCode",method,"clientId","cancelRestocked",
   "createdAt","updatedAt")
  values ('ord-mobile',now(),'PENDING_PAYMENT','PC-9999','CASH','c1',
   false,now(),now())`);
cn = await clinicNotif('mobile-reservation:ord-mobile');
ok(cn.length === 1 && cn[0].kind === 'ORDER' && cn[0].href === '/orders',
  'mobile reservation creates staff ORDER bell');
// chat + unread
await asUid(CUSTOMER, `insert into public."Thread"
  (id,title,subtitle,unread,"petId","createdAt","updatedAt","clientId")
  values ('th1','Biscuit chat','',false,'p1',now(),now(),'c1')`);
ok((await db.query(`select unread from public."Thread" where id='th1'`))
  .rows[0].unread === true, 'customer thread starts unread for staff');
await db.exec(`update public."Thread" set unread=false where id='th1'`);
await asUid(CUSTOMER, `insert into public."ThreadMessage"
  (id,"threadId",author,text,at,kind,"sentByMe","createdAt","authorClientId")
  values ('msg1','th1','CUSTOMER','Is Biscuit ok?',now(),'TEXT',false,now(),'c1')`);
cn = await clinicNotif('mobile-chat:msg1');
ok(cn.length === 1 && cn[0].kind === 'INBOX' && cn[0].href === '/inbox',
  'customer chat message creates staff INBOX bell');
ok((await db.query(`select unread from public."Thread" where id='th1'`))
  .rows[0].unread === true, 'customer message sets thread unread');
// feedback + triage
await asUid(CUSTOMER, `insert into public."Feedback"
  (id,"ownerId","petName",rating,comment,"createdAt")
  values ('fb1','c1','Biscuit',5,'Great care',now())`);
cn = await clinicNotif('mobile-feedback:fb1');
ok(cn.length === 1 && cn[0].href === '/analytics',
  'feedback creates staff bell');
await asUid(CUSTOMER, `insert into public."TriageCase"
  (id,"petId",summary,urgency,recommendation,route,"reviewStatus",
   "createdAt","updatedAt","clientId")
  values ('tc1','p1','Not eating','URGENT','Come in','EMERGENCY','NEW',
   now(),now(),'c1')`);
cn = await clinicNotif('mobile-triage:tc1');
ok(cn.length === 1 && cn[0].kind === 'TRIAGE' && cn[0].urgent === true,
  'urgent mobile triage creates urgent staff bell');
// customer cannot forge staff notifications
const forge = await as('authenticated', CUSTOMER,
  `insert into public."ClinicNotification"
     (id,kind,title,body,href) values ('x','BOOKING','fake','fake','/')`);
ok(!!forge.error, 'customer cannot insert ClinicNotification directly');
const forgeFn = await as('authenticated', CUSTOMER,
  `select public._clinic_notify_mobile('BOOKING','f','f','/',false,'e','d','s')`);
ok(!!forgeFn.error, 'customer cannot call notify helper');
// staff-created appointment notifies customer on creation
const staffAppt = await as('authenticated', ADMIN,
  `select public.create_appointment(
     '{"petId":"p1","serviceId":"svc-check","staffId":"legacy-doctor",
       "start":"2030-01-05T10:00:00"}'::jsonb) as v`);
ok(!staffAppt.error, 'staff creates appointment' + (staffAppt.error ?? ''));
const staffApptId = staffAppt.rows[0].v.appointment?.id
  ?? staffAppt.rows[0].v.id;
ok((await db.query(`select count(*)::int n
  from public."CustomerNotification"
  where kind='appointment' and "clientId"='c1'
    and params->>'appointmentId'='${staffApptId}'`)).rows[0].n === 1,
  'staff-created appointment notifies customer immediately');

// ---- Migration 16: medical release + product visibility ------------
const note = await as('authenticated', DOCTOR,
  `select public.add_visit_note('p1',
     '{"date":"2026-12-31","subjective":"Lethargic",
       "assessment":"Dehydration","plan":"Fluids"}'::jsonb) as v`);
ok(!note.error, 'doctor adds visit note' + (note.error ?? ''));
const noteRow = await db.query(
  `select "releasedAt" is not null rel from public."VisitNote"
    where "petId"='p1' order by "createdAt" desc limit 1`);
ok(noteRow.rows[0].rel === true, 'visit note releasedAt set on create');
const custNotes = await as('authenticated', CUSTOMER,
  `select id from public."VisitNote" where "petId"='p1'`);
ok(custNotes.rows.length >= 1, 'customer can read released visit note');
ok((await db.query(`select count(*)::int n
  from public."CustomerNotification"
  where kind='record' and "clientId"='c1'
    and "sourceRef" like 'visitnote:%'`)).rows[0].n === 1,
  'visit note release sends customer record notification');
const lab = await as('authenticated', DOCTOR,
  `select public.add_medical_record('p1','lab-results',
     '{"name":"CBC","date":"2026-12-31","result":"Normal","flag":"NORMAL"}'::jsonb) as v`);
ok(!lab.error, 'doctor adds lab result' + (lab.error ?? ''));
ok((await db.query(`select "releasedAt" is not null rel
  from public."LabResult" where "petId"='p1'`)).rows[0].rel === true,
  'lab releasedAt set on create');
ok((await as('authenticated', CUSTOMER,
  `select id from public."LabResult" where "petId"='p1'`)).rows.length === 1,
  'customer can read released lab');
ok((await db.query(`select count(*)::int n
  from public."CustomerNotification"
  where kind='record' and "sourceRef" like 'labresult:%'`)).rows[0].n === 1,
  'lab release sends customer record notification');
const tl = await as('authenticated', DOCTOR,
  `select public.add_medical_record('p1','timeline-entries',
     '{"date":"2026-12-31","title":"Checkup","detail":"All good"}'::jsonb) as v`);
ok(!tl.error, 'doctor adds timeline entry' + (tl.error ?? ''));
ok((await as('authenticated', CUSTOMER,
  `select id from public."TimelineEntry" where "petId"='p1'`)).rows.length === 1,
  'customer can read released timeline entry');
// website-added product visible in mobile shop by default
const visProd = await as('authenticated', ADMIN,
  `select public.add_product(
     '{"name":"Visible Shampoo","need":"Grooming","category":"shampoo & grooming","price":200,"stock":5}'::jsonb) as v`);
ok(!visProd.error, 'staff adds product' + (visProd.error ?? ''));
const visId = visProd.rows[0].v.product.id;
ok((await db.query(`select "customerVisible" v from public."Product"
  where id='${visId}'`)).rows[0].v === true,
  'website-added product customerVisible=true');
ok((await as('authenticated', CUSTOMER,
  `select id from public.customer_products where id='${visId}'`))
  .rows.length === 1, 'website product appears in customer_products');
await db.exec(`insert into public."Product"
  (id,name,"priceCentavos",stock,restricted,need,category,"createdAt","updatedAt")
  values ('prod-svc','Service Insert',100,1,false,'all','x',now(),now())`);
ok((await db.query(`select "customerVisible" v from public."Product"
  where id='prod-svc'`)).rows[0].v === false,
  'non-staff insert keeps explicit (hidden) visibility');

// ---- Migration 17: scheduled announcements -------------------------
const schedDraft = await as('authenticated', ADMIN,
  `select public.save_announcement_draft(
     '{"title":"Due soon","body":"b","audience":"all","channel":"in-app"}'::jsonb) as v`);
const schedId = schedDraft.rows[0].v.id;
await db.exec(`update public."Announcement"
  set status='SCHEDULED',
      "scheduledFor"=to_char(now() at time zone 'Asia/Manila'
        - interval '1 minute','YYYY-MM-DD"T"HH24:MI:SS')
  where id='${schedId}'`);
const futureDraft = await as('authenticated', ADMIN,
  `select public.save_announcement_draft(
     '{"title":"Future","body":"b","audience":"all","channel":"in-app"}'::jsonb) as v`);
const futureId = futureDraft.rows[0].v.id;
await db.exec(`update public."Announcement"
  set status='SCHEDULED',
      "scheduledFor"=to_char(now() at time zone 'Asia/Manila'
        + interval '1 day','YYYY-MM-DD"T"HH24:MI:SS')
  where id='${futureId}'`);
const dueRun = await db.query(
  `select public.send_due_announcements() as n`);
ok(dueRun.rows[0].n === 1, 'due sender sends exactly the due one');
ok((await db.query(`select status::text s,"sentAt" is not null sent
  from public."Announcement" where id='${schedId}'`)).rows[0].s === 'SENT',
  'due announcement now SENT');
ok((await db.query(`select status::text s from public."Announcement"
  where id='${futureId}'`)).rows[0].s === 'SCHEDULED',
  'not-yet-due announcement stays SCHEDULED');
ok((await db.query(`select count(*)::int n
  from public."CustomerNotification"
  where params->>'announcementId'='${schedId}'`)).rows[0].n >= 1,
  'scheduled send fans out customer notifications');
ok((await clinicNotif(`announcement:sent:${schedId}`)).length === 1,
  'scheduled send creates staff bell (undo-retractable dedupe)');
const dueRun2 = await db.query(
  `select public.send_due_announcements() as n`);
ok(dueRun2.rows[0].n === 0, 'due sender idempotent on re-run');
const undoSched = await as('authenticated', ADMIN,
  `select public.undo_send_announcement('${schedId}') as v`);
ok(!undoSched.error, 'undo still works after scheduled send');
ok((await db.query(`select count(*)::int n
  from public."CustomerNotification"
  where params->>'announcementId'='${schedId}'`)).rows[0].n === 0,
  'undo retracts scheduled-send notifications');
const custDue = await as('authenticated', CUSTOMER,
  `select public.send_due_announcements()`);
ok(!!custDue.error, 'customer cannot run due sender');

// ---- Migration 18: presence + directory ----------------------------
const hb = await as('authenticated', DOCTOR,
  `select public.staff_heartbeat_me() as v`);
ok(!hb.error && hb.rows[0].v === true, 'staff heartbeat succeeds');
ok((await db.query(`select "userId" from public."StaffPresence"`))
  .rows.some((r) => r.userId === 'legacy-doctor'),
  'presence keyed by legacy user id');
ok((await db.query(`select public.clinic_online() as v`)).rows[0].v === true,
  'clinic_online true after heartbeat');
const hbCust = await as('authenticated', CUSTOMER,
  `select public.staff_heartbeat_me() as v`);
ok(!hbCust.error && hbCust.rows[0].v === false,
  'customer heartbeat refused (no profile)');
const dir = await as('authenticated', CUSTOMER,
  `select id, name, "clinicalRole"::text cr
     from public.customer_staff_directory order by name`);
ok(dir.rows.some((r) => r.id === 'legacy-doctor' && r.cr === 'VET'),
  'directory shows doctor from profile');
ok(dir.rows.filter((r) => r.id === 'legacy-doctor').length === 1,
  'directory does not duplicate legacy+profile rows');

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
