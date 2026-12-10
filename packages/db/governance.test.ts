import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { after, before, test } from 'node:test';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import { dispatchNext } from '../analytics/dispatch.ts';
import {
  createOffer, databaseRoles, decideOffer, eraseParticipant, getOffer, migrate, openDatabase, openSession, readContributions, resolveParticipant, sweepExpiredSessions, authenticateSession,
  retentionAlerts, retentionStatus, setAnalyticsConsent, StoreError, sweepRetention,
} from './index.ts';
import { linkSource, recordPurchase, recordRefund, sourceHealth, unlinkSource } from './sources.ts';
import type { CreateOffer, Database } from './index.ts';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database before running database tests.');
const admin = openDatabase(connectionString);
const schemaName = 'governance_test_' + randomUUID().replaceAll('-', '');
const opened: Kysely<Database>[] = [];
let owner: Kysely<Database>;
let app: Kysely<Database>;
let reporting: Kysely<Database>;
let deletion: Kysely<Database>;

function connect(schema: string, role?: string): Kysely<Database> {
  const url = new URL(connectionString!);
  const options = [url.searchParams.get('options') ?? '', '-c search_path=' + schema, role ? '-c role=' + role : '']
    .join(' ').trim();
  url.searchParams.set('options', options);
  const db = openDatabase(url.toString());
  opened.push(db);
  return db;
}

before(async () => {
  await sql`CREATE SCHEMA ${sql.id(schemaName)}`.execute(admin);
  owner = connect(schemaName);
  await migrate(owner);
  app = connect(schemaName, databaseRoles.app);
  reporting = connect(schemaName, databaseRoles.reporting);
  deletion = connect(schemaName, databaseRoles.deletion);
});

after(async () => {
  try {
    await Promise.all(opened.map(db => db.destroy()));
    await sql`DROP SCHEMA IF EXISTS ${sql.id(schemaName)} CASCADE`.execute(admin);
  } finally {
    await admin.destroy();
  }
});

function quote(participantId: string = randomUUID()): CreateOffer {
  return { participantId, sourceEventId: randomUUID(), rewardCents: 25, expiresAt: new Date(Date.now() + 3_600_000) };
}

const denied = /permission denied/;
const storeCode = (code: StoreError['code']) => (error: unknown) => error instanceof StoreError && error.code === code;

/** Seeds an accepted offer whose category fell due at `deleteAfter`, as a historical row. */
async function seedDueContribution(participantId: string, deleteAfter: Date): Promise<string> {
  const id = randomUUID();
  await owner.transaction().execute(async tx => {
    await tx.insertInto('participants').values({ id: participantId }).onConflict(c => c.column('id').doNothing()).execute();
    await tx.insertInto('offers').values({
      id, participant_id: participantId, source_event_id: randomUUID(), analytics_id: randomUUID(),
      terms_version: 'purchase-category-v1', recipient: 'Molterra', purpose: 'First-party purchase category research',
      permitted_field: 'purchase_category', retention_days: 30, reward_cents: 25, currency: 'USD',
      created_at: new Date(0), expires_at: new Date(86_400_000),
    }).execute();
    await tx.insertInto('offer_decisions').values({ offer_id: id, decision: 'accept', decided_at: new Date(1000) }).execute();
    await tx.insertInto('contributions').values({ offer_id: id, category: 'dining', delete_after: deleteAfter }).execute();
    await tx.insertInto('reward_transfers').values({
      offer_id: id, credit_participant_id: participantId, amount_cents: 25, currency: 'USD', recorded_at: new Date(1000),
    }).execute();
  });
  return id;
}

test('the service role runs the whole offer journey without reading categories or rewriting history', async () => {
  const input = quote();
  await setAnalyticsConsent(app, input.participantId, true);
  const offer = await createOffer(app, input);
  assert.equal((await createOffer(app, input)).id, offer.id);
  const accept = { participantId: input.participantId, offerId: offer.id, decision: 'accept', category: 'transport' } as const;
  assert.equal((await decideOffer(app, accept)).status, 'accepted');
  assert.equal((await decideOffer(app, accept)).status, 'accepted');
  await assert.rejects(decideOffer(app, { ...accept, category: 'dining' }), storeCode('conflict'));
  const declined = await createOffer(app, quote(input.participantId));
  assert.equal((await decideOffer(app, { participantId: input.participantId, offerId: declined.id, decision: 'decline' })).status, 'declined');
  assert.equal((await getOffer(app, input.participantId, offer.id)).status, 'accepted');
  const sent: string[] = [];
  while (await dispatchNext(app, async row => { sent.push(row.event); }) !== 'idle');
  assert.deepEqual(sent.sort(), ['offer_accepted', 'offer_created', 'offer_created', 'offer_declined', 'reward_credited']);
  await setAnalyticsConsent(app, input.participantId, false);

  await assert.rejects(app.selectFrom('contributions').select('category').execute(), denied);
  await assert.rejects(app.deleteFrom('contributions').execute(), denied);
  await assert.rejects(app.updateTable('offers').set({ reward_cents: 1 }).execute(), denied);
  await assert.rejects(app.deleteFrom('offer_decisions').execute(), denied);
  await assert.rejects(app.selectFrom('contribution_access_log').selectAll().execute(), denied);
  await assert.rejects(readContributions(app, 'pilot_research'), denied);
  await assert.rejects(sweepRetention(app), denied);
  await assert.rejects(eraseParticipant(app, input.participantId), denied);
  await assert.rejects(sql`CREATE TABLE app_owned (id int)`.execute(app), denied);
  // The erasure switch is a session setting anyone can set; privileges still stop the service role.
  await assert.rejects(app.transaction().execute(async tx => {
    await sql`SELECT set_config('molterra.erasing_participant', ${input.participantId}, true)`.execute(tx);
    await tx.deleteFrom('offers').where('id', '=', declined.id).execute();
  }), denied);
  await assert.rejects(owner.transaction().execute(async tx => {
    await sql`SELECT set_config('molterra.erasing_participant', ${input.participantId}, true)`.execute(tx);
    await tx.updateTable('offers').set({ reward_cents: 99 }).where('id', '=', offer.id).execute();
  }), /immutable/);
});

test('reporting reads the ledger and every contribution read is logged without its values', async () => {
  const input = quote();
  const offer = await createOffer(owner, input);
  await decideOffer(owner, { participantId: input.participantId, offerId: offer.id, decision: 'accept', category: 'groceries' });

  const ledger = await reporting.selectFrom('reward_transfers').select(['amount_cents', 'credit_participant_id'])
    .where('offer_id', '=', offer.id).execute();
  assert.deepEqual(ledger, [{ amount_cents: 25, credit_participant_id: input.participantId }]);
  assert.equal((await reporting.selectFrom('offers').select(['id', 'reward_cents', 'terms_version'])
    .where('id', '=', offer.id).executeTakeFirstOrThrow()).reward_cents, 25);
  await assert.rejects(reporting.selectFrom('offers').select('source_event_id').execute(), denied);
  await assert.rejects(reporting.selectFrom('contributions').select('category').execute(), denied);
  await assert.rejects(reporting.selectFrom('analytics_outbox').selectAll().execute(), denied);
  await assert.rejects(reporting.selectFrom('participants').selectAll().execute(), denied);
  await assert.rejects(reporting.insertInto('contribution_access_log').values({
    login: 'forged', active_role: null, purpose: 'pilot_research', participant_id: null, rows_returned: 0,
  }).execute(), denied);
  await assert.rejects(sweepRetention(reporting), denied);

  const own = await readContributions(reporting, 'participant_access_request', input.participantId);
  assert.deepEqual(own.map(row => [row.offerId, row.category]), [[offer.id, 'groceries']]);
  await assert.rejects(readContributions(reporting, 'participant_access_request'), /names one participant/);
  await assert.rejects(readContributions(reporting, 'resale' as 'pilot_research'), /unknown contribution access purpose/);
  const all = await readContributions(reporting, 'pilot_research');
  assert.ok(all.length >= 1);

  const log = await reporting.selectFrom('contribution_access_log').selectAll().orderBy('id').execute();
  assert.deepEqual(log.map(row => [row.active_role, row.purpose, row.participant_id, row.rows_returned]), [
    [databaseRoles.reporting, 'participant_access_request', input.participantId, 1],
    [databaseRoles.reporting, 'pilot_research', null, all.length],
  ]);
  assert.ok(log.every(row => row.login.length > 0 && !JSON.stringify(row).includes('groceries')));
  await assert.rejects(owner.deleteFrom('contribution_access_log').execute(), /append-only/);
  await assert.rejects(sql`TRUNCATE contribution_access_log`.execute(owner), /append-only/);
});

test('the scheduled sweep deletes due fields, reports late deletions and alerts on overdue rows', async () => {
  const hour = 3_600_000;
  const now = Date.now();
  const onTime = await seedDueContribution(randomUUID(), new Date(now - 30 * 60_000));
  const missed = await seedDueContribution(randomUUID(), new Date(now - 5 * hour));
  const current = quote();
  const kept = await createOffer(owner, current);
  await decideOffer(owner, { participantId: current.participantId, offerId: kept.id, decision: 'accept', category: 'other' });

  const before = await retentionStatus(deletion);
  assert.equal(before.overdueRows, 1n);
  assert.ok(before.oldestOverdueSeconds >= 5n * 3600n);
  assert.match(retentionAlerts(before, new Date()).join('\n'), /1 contribution field\(s\) overdue/);
  await assert.rejects(deletion.selectFrom('contributions').select('category').execute(), denied);
  const readable = (await readContributions(reporting, 'security_investigation')).map(row => row.offerId);
  assert.ok(readable.includes(kept.id) && !readable.includes(onTime) && !readable.includes(missed));

  const sweep = await sweepRetention(deletion);
  assert.equal(sweep.deleted, 2n);
  assert.equal(sweep.late, 1n);
  assert.ok(sweep.maxLateSeconds >= 5n * 3600n);
  const after = await retentionStatus(deletion);
  assert.equal(after.overdueRows, 0n);
  assert.deepEqual(retentionAlerts(after, new Date(), sweep), [`Sweep deleted 1 field(s) late; worst ${sweep.maxLateSeconds}s past due (missed schedule)`]);
  assert.deepEqual(retentionAlerts(after, new Date(), await sweepRetention(deletion)), []);
  assert.match(retentionAlerts(after, new Date(Date.now() + 3 * hour)).join('\n'), /Last retention sweep ran/);

  const remaining = await owner.selectFrom('contributions').select('offer_id')
    .where('offer_id', 'in', [onTime, missed, kept.id]).execute();
  assert.deepEqual(remaining, [{ offer_id: kept.id }]);
  assert.equal((await owner.selectFrom('reward_transfers').select('offer_id').where('offer_id', 'in', [onTime, missed]).execute()).length, 2);
  const runs = await reporting.selectFrom('retention_sweeps').select(['deleted', 'late']).orderBy('id').execute();
  assert.deepEqual(runs[0], { deleted: '2', late: '1' });
  await assert.rejects(app.insertInto('contributions').values({ offer_id: onTime, category: 'dining', delete_after: new Date(now + hour) })
    .execute(), /stored only with its acceptance/);
});

test('erasure removes the account except the balanced ledger and blocks further intake', async () => {
  const identity = { issuer: 'https://core.test', subject: randomUUID() };
  const participantId = await resolveParticipant(app, identity);
  await openSession(app, participantId);
  const subjectRef = randomUUID();
  const linkId = await linkSource(app, { participantId, source: 'square', subjectRef });
  await sql`UPDATE source_links SET linked_at = clock_timestamp() - interval '1 minute' WHERE id = ${linkId}`.execute(owner);
  const purchase = (purchaseRef: string) => recordPurchase(app, {
    source: 'square', deliveryRef: randomUUID(), purchaseRef, subjectRef, occurredAt: new Date(),
    paymentCreatedAt: new Date(), rewardCents: 25, offerTtlMs: 3_600_000,
  });
  const refundedRef = randomUUID();
  const refunded = await purchase(refundedRef);
  assert.equal(refunded.outcome, 'accepted');
  assert.equal((await recordRefund(app, { source: 'square', deliveryRef: randomUUID(), purchaseRef: refundedRef })).reason, 'offer_withdrawn');
  assert.equal((await sourceHealth(reporting, 'square')).offerLatencyMs.samples >= 1, true);
  const refundedOffer = 'offerId' in refunded ? refunded.offerId : '';
  const { analytics_id: refundedAnalyticsId } = await owner.selectFrom('offers').select('analytics_id')
    .where('id', '=', refundedOffer).executeTakeFirstOrThrow();
  const bystander = quote();
  const bystanderOffer = await createOffer(owner, bystander);
  await decideOffer(owner, { participantId: bystander.participantId, offerId: bystanderOffer.id, decision: 'accept', category: 'dining' });

  await setAnalyticsConsent(owner, participantId, true);
  const paidInput = quote(participantId);
  const paid = await createOffer(owner, paidInput);
  await decideOffer(owner, { participantId, offerId: paid.id, decision: 'accept', category: 'groceries' });
  while (await dispatchNext(owner, async () => {}) !== 'idle');
  const declined = await createOffer(owner, quote(participantId));
  await decideOffer(owner, { participantId, offerId: declined.id, decision: 'decline' });
  const pending = await createOffer(owner, quote(participantId));
  const ledgerBefore = await owner.selectFrom('reward_transfers').selectAll().orderBy('offer_id').execute();

  const erased = await eraseParticipant(deletion, participantId);
  assert.deepEqual({ ...erased, erasedAt: undefined }, {
    erasedAt: undefined, contributionsDeleted: 1, offersDeleted: 3, analyticsEventsDeleted: 6, ledgerOffersRetained: 1,
    analyticsIds: [paid.analyticsId, declined.analyticsId, pending.analyticsId, refundedAnalyticsId].sort(),
  });

  const offers = await owner.selectFrom('offers').selectAll().where('participant_id', '=', participantId).execute();
  assert.equal(offers.length, 1);
  const [kept] = offers;
  assert.ok(kept);
  assert.equal(kept.id, paid.id);
  assert.notEqual(kept.source_event_id, paidInput.sourceEventId);
  assert.notEqual(kept.analytics_id, paid.analyticsId);
  assert.deepEqual(await owner.selectFrom('offer_decisions').select(['offer_id', 'decision'])
    .where('offer_id', 'in', [paid.id, declined.id, pending.id]).execute(), [{ offer_id: paid.id, decision: 'accept' }]);
  assert.deepEqual(await owner.selectFrom('contributions').select('offer_id').where('offer_id', '=', paid.id).execute(), []);
  assert.deepEqual(await owner.selectFrom('analytics_outbox').select('id').where('participant_id', '=', participantId).execute(), []);
  assert.deepEqual(await owner.selectFrom('participants').selectAll().where('id', '=', participantId).execute(),
    [{ id: participantId, analytics_enabled: false }]);
  assert.deepEqual(await owner.selectFrom('reward_transfers').selectAll().orderBy('offer_id').execute(), ledgerBefore);
  assert.equal((await owner.selectFrom('contributions').select('category').where('offer_id', '=', bystanderOffer.id)
    .executeTakeFirstOrThrow()).category, 'dining');

  assert.deepEqual(await owner.selectFrom('participant_identities').select('subject').where('participant_id', '=', participantId).execute(), []);
  assert.deepEqual(await owner.selectFrom('consumer_sessions').select('token_hash').where('participant_id', '=', participantId).execute(), []);
  assert.notEqual(await resolveParticipant(app, identity), participantId);
  await assert.rejects(openSession(app, participantId), /erased/);
  assert.deepEqual(await owner.selectFrom('source_links').select('id').where('participant_id', '=', participantId).execute(), []);
  assert.deepEqual(await owner.selectFrom('source_purchases').select('purchase_ref').where('purchase_ref', '=', refundedRef).execute(), []);
  assert.deepEqual(await owner.selectFrom('offer_withdrawals').select('offer_id').where('offer_id', '=', refundedOffer).execute(), []);
  assert.equal((await purchase(randomUUID())).reason, 'unlinked');
  await assert.rejects(linkSource(app, { participantId, source: 'square', subjectRef }), storeCode('not_found'));
  await assert.rejects(owner.insertInto('source_links').values({ id: randomUUID(), participant_id: participantId, source: 'square', subject_ref: randomUUID() })
    .execute(), /participant account was erased/);

  const again = await eraseParticipant(deletion, participantId);
  assert.equal(again.erasedAt.getTime(), erased.erasedAt.getTime());
  assert.deepEqual([again.contributionsDeleted, again.offersDeleted, again.analyticsEventsDeleted, again.ledgerOffersRetained, again.analyticsIds],
    [0, 0, 0, 1, []]);
  assert.deepEqual(await owner.selectFrom('offers').select(['source_event_id', 'analytics_id']).where('id', '=', paid.id).execute(),
    [{ source_event_id: kept.source_event_id, analytics_id: kept.analytics_id }]);
  await assert.rejects(app.insertInto('contributions').values({ offer_id: paid.id, category: 'groceries', delete_after: new Date(Date.now() + 3_600_000) })
    .execute(), /stored only with its acceptance/);
  await assert.rejects(createOffer(app, quote(participantId)), storeCode('not_found'));
  await assert.rejects(createOffer(app, paidInput), storeCode('not_found'));
  await assert.rejects(setAnalyticsConsent(app, participantId, true), storeCode('not_found'));
  await assert.rejects(decideOffer(app, { participantId, offerId: paid.id, decision: 'accept', category: 'groceries' }), storeCode('not_found'));
  await assert.rejects(owner.insertInto('offers').values({
    ...kept, id: randomUUID(), source_event_id: randomUUID(), analytics_id: randomUUID(),
  }).execute(), /participant account was erased/);
  await assert.rejects(owner.updateTable('participants').set({ analytics_enabled: true }).where('id', '=', participantId).execute(),
    /participant account was erased/);
  await assert.rejects(owner.deleteFrom('participant_erasures').execute(), /append-only/);
  await assert.rejects(eraseParticipant(deletion, randomUUID()), /participant not found/);
});

test('a session opened while erasure runs is refused, and the deletion role purges only expired sessions', async () => {
  const participantId = await resolveParticipant(app, { issuer: 'https://core.test', subject: randomUUID() });
  const live = await openSession(app, participantId);
  await owner.insertInto('consumer_sessions').values({ token_hash: 'e'.repeat(64), participant_id: participantId,
    created_at: sql<Date>`clock_timestamp() - interval '2 hours'`, expires_at: sql<Date>`clock_timestamp() - interval '1 hour'` }).execute();
  await assert.rejects(deletion.deleteFrom('consumer_sessions').execute(), denied);
  assert.ok(await sweepExpiredSessions(deletion) >= 1n);
  assert.equal((await owner.selectFrom('consumer_sessions').select('token_hash').where('participant_id', '=', participantId).execute()).length, 1);
  assert.equal(await authenticateSession(app, live.token), participantId);

  let racing: Promise<unknown> | undefined;
  await owner.transaction().execute(async tx => {
    await sql`SELECT 1 FROM participants WHERE id = ${participantId} FOR UPDATE`.execute(tx);
    await tx.insertInto('participant_erasures').values({ participant_id: participantId }).execute();
    racing = openSession(app, participantId).then(() => 'opened', error => error);
    await new Promise(resolve => setTimeout(resolve, 200));
  });
  assert.match(String(await racing), /erased/);
});

test('an updated purchase must fall inside the current enrollment, including after an account relink', async () => {
  const subjectRef = randomUUID();
  const participantId = randomUUID();
  const purchaseRef = randomUUID();
  const replay = (paymentCreatedAt: Date) => recordPurchase(app, {
    source: 'square', deliveryRef: randomUUID(), purchaseRef, subjectRef, occurredAt: new Date(),
    paymentCreatedAt, rewardCents: 25, offerTtlMs: 3_600_000,
  });
  const firstLink = await linkSource(app, { participantId, source: 'square', subjectRef });
  await sql`UPDATE source_links SET linked_at = clock_timestamp() - interval '1 minute' WHERE id = ${firstLink}`.execute(owner);
  assert.equal((await replay(new Date(Date.now() - 120_000))).reason, 'unlinked');
  const purchasedByFirstParticipantAt = new Date(Date.now() - 30_000);
  await unlinkSource(app, participantId, 'square');
  await linkSource(app, { participantId: randomUUID(), source: 'square', subjectRef });
  assert.equal((await replay(purchasedByFirstParticipantAt)).reason, 'unlinked');
  assert.equal(await owner.selectFrom('source_purchases').select('purchase_ref').where('purchase_ref', '=', purchaseRef).executeTakeFirst(), undefined);
});

test('a disconnect committed while a purchase is in flight creates no purchase or offer', async () => {
  const participantId = randomUUID();
  const subjectRef = randomUUID();
  const purchaseRef = randomUUID();
  const linkId = await linkSource(app, { participantId, source: 'square', subjectRef });
  await sql`UPDATE source_links SET linked_at = clock_timestamp() - interval '1 minute' WHERE id = ${linkId}`.execute(owner);
  let inFlight: ReturnType<typeof recordPurchase> | undefined;
  await owner.transaction().execute(async tx => {
    // A disconnect has modified the row but not yet committed. READ COMMITTED can still see
    // the old version, so an unlocked eligibility check alone would issue an offer.
    await tx.updateTable('source_links').set({ unlinked_at: sql<Date>`clock_timestamp()` }).where('id', '=', linkId).execute();
    inFlight = recordPurchase(app, {
      source: 'square', deliveryRef: randomUUID(), purchaseRef, subjectRef, occurredAt: new Date(),
      paymentCreatedAt: new Date(), rewardCents: 25, offerTtlMs: 3_600_000,
    });
    const { pid } = (await sql<{ pid: number }>`SELECT pg_backend_pid() AS pid`.execute(tx)).rows[0]!;
    const deadline = Date.now() + 5_000;
    // Verify the intake transaction is waiting on the uncommitted disconnect before releasing it.
    while (true) {
      const waiters = await sql<{ waiting: boolean }>`SELECT EXISTS (
        SELECT FROM pg_locks WHERE NOT granted AND ${pid} = ANY(pg_blocking_pids(pid))
      ) AS waiting`.execute(tx);
      if (waiters.rows[0]!.waiting) break;
      assert.ok(Date.now() < deadline, 'intake never waited for the disconnect');
      await new Promise(resolve => setTimeout(resolve, 10));
    }
  });
  assert.equal((await inFlight)?.reason, 'unlinked');
  assert.deepEqual(await owner.selectFrom('source_purchases').select('purchase_ref').where('purchase_ref', '=', purchaseRef).execute(), []);
  assert.deepEqual(await owner.selectFrom('offers').select('id').where('participant_id', '=', participantId).execute(), []);
});

test('erasure waits for a Square refund holding the purchase instead of deadlocking', async () => {
  const participantId = await resolveParticipant(app, { issuer: 'https://core.test', subject: randomUUID() });
  const subjectRef = randomUUID();
  const purchaseRef = randomUUID();
  const linkId = await linkSource(app, { participantId, source: 'square', subjectRef });
  await sql`UPDATE source_links SET linked_at = clock_timestamp() - interval '1 minute' WHERE id = ${linkId}`.execute(owner);
  const offered = await recordPurchase(app, {
    source: 'square', deliveryRef: randomUUID(), purchaseRef, subjectRef, occurredAt: new Date(),
    paymentCreatedAt: new Date(), rewardCents: 25, offerTtlMs: 3_600_000,
  });
  assert.equal(offered.reason, 'offer_created');
  const { purchase_ref: storedRef } = await owner.selectFrom('source_purchases').select('purchase_ref')
    .where('offer_id', '=', 'offerId' in offered ? offered.offerId : '').executeTakeFirstOrThrow();

  let erasing: Promise<unknown> | undefined;
  await owner.transaction().execute(async tx => {
    // The lock order of recordRefund: the purchase row, then its participant.
    await sql`SELECT 1 FROM source_purchases WHERE purchase_ref = ${storedRef} FOR UPDATE`.execute(tx);
    erasing = eraseParticipant(deletion, participantId);
    await new Promise(resolve => setTimeout(resolve, 200));
    await sql`SELECT 1 FROM participants WHERE id = ${participantId} FOR UPDATE`.execute(tx);
  });
  assert.equal((await erasing as { offersDeleted: number }).offersDeleted, 1);
  assert.deepEqual(await owner.selectFrom('source_purchases').select('purchase_ref').where('purchase_ref', '=', storedRef).execute(), []);
});

test('migrations run as a schema owner without superuser rights', async () => {
  const migrator = 'migrator_test_' + randomUUID().replaceAll('-', '').slice(0, 12);
  const schema = migrator + '_schema';
  await sql`CREATE ROLE ${sql.id(migrator)} NOLOGIN NOSUPERUSER CREATEROLE`.execute(admin);
  try {
    await sql`CREATE SCHEMA ${sql.id(schema)} AUTHORIZATION ${sql.id(migrator)}`.execute(admin);
    const db = connect(schema, migrator);
    await migrate(db);
    await migrate(db);
    const { rows } = await sql<{ owner: string }>`SELECT DISTINCT tableowner AS owner FROM pg_tables WHERE schemaname = ${schema}`.execute(admin);
    assert.deepEqual(rows, [{ owner: migrator }]);
    await db.destroy();
    opened.splice(opened.indexOf(db), 1);
  } finally {
    await sql`DROP SCHEMA IF EXISTS ${sql.id(schema)} CASCADE`.execute(admin);
    await sql`DROP ROLE ${sql.id(migrator)}`.execute(admin);
  }
});

// Each new table or view needs an explicit access and erasure decision here and in
// docs/privacy-security-register.md before it can ship.
const relationPolicies: Record<string, { app: string; reporting: string; deletion: string; erasure: string }> = {
  participants: { app: 'INSERT, SELECT, UPDATE(analytics_enabled)', reporting: '', deletion: '', erasure: 'kept as the ledger account; analytics off' },
  offers: { app: 'INSERT, SELECT', reporting: 'SELECT(no event links)', deletion: '', erasure: 'unpaid deleted; paid kept, links replaced' },
  offer_decisions: { app: 'INSERT, SELECT', reporting: 'SELECT', deletion: '', erasure: 'unpaid deleted; accept kept' },
  contributions: { app: 'INSERT', reporting: '', deletion: '', erasure: 'deleted' },
  reward_transfers: { app: 'INSERT, SELECT', reporting: 'SELECT', deletion: '', erasure: 'kept' },
  participant_identities: { app: 'INSERT, SELECT', reporting: '', deletion: '', erasure: 'deleted' },
  source_links: { app: 'INSERT, SELECT, UPDATE(unlinked_at)', reporting: '', deletion: '', erasure: 'deleted' },
  source_deliveries: { app: 'INSERT, SELECT', reporting: '', deletion: '', erasure: 'no participant data; purged after 7 days' },
  source_purchases: { app: 'INSERT, SELECT, UPDATE(offer_id)', reporting: 'SELECT(timing only)', deletion: '', erasure: 'deleted' },
  offer_withdrawals: { app: 'INSERT, SELECT', reporting: 'SELECT', deletion: '', erasure: 'deleted with the unpaid offer' },
  source_health_counts: { app: 'INSERT, SELECT, UPDATE(count)', reporting: 'SELECT', deletion: '', erasure: 'no participant data' },
  consumer_sessions: { app: 'DELETE, INSERT, SELECT', reporting: '', deletion: '', erasure: 'deleted' },
  analytics_outbox: { app: 'DELETE, INSERT, SELECT, UPDATE(delivery)', reporting: '', deletion: '', erasure: 'deleted' },
  participant_erasures: { app: 'SELECT', reporting: 'SELECT', deletion: '', erasure: 'kept: blocks re-intake' },
  retention_sweeps: { app: '', reporting: 'SELECT', deletion: '', erasure: 'no participant data' },
  contribution_access_log: { app: '', reporting: 'SELECT', deletion: '', erasure: 'kept: security record' },
  retention_status: { app: '', reporting: 'SELECT', deletion: 'SELECT', erasure: 'no participant data' },
  kysely_migration: { app: '', reporting: '', deletion: '', erasure: 'no participant data' },
  kysely_migration_lock: { app: '', reporting: '', deletion: '', erasure: 'no participant data' },
};

test('every relation has a declared role and erasure policy, and roles hold only declared table privileges', async () => {
  const { rows: relations } = await sql<{ name: string }>`
    SELECT c.relname AS name FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = ${schemaName} AND c.relkind IN ('r', 'v', 'm', 'p', 'f') ORDER BY 1`.execute(admin);
  assert.deepEqual(relations.map(row => row.name), Object.keys(relationPolicies).sort());

  const { rows: grants } = await sql<{ grantee: string; name: string; privilege: string }>`
    SELECT grantee, table_name AS name, privilege_type AS privilege FROM information_schema.role_table_grants
    WHERE table_schema = ${schemaName} AND grantee = ANY(${Object.values(databaseRoles)})
    UNION
    SELECT grantee, table_name, privilege_type || '(' || column_name || ')' FROM information_schema.column_privileges
    WHERE table_schema = ${schemaName} AND grantee = ANY(${Object.values(databaseRoles)})
      AND (grantee, table_name, privilege_type) NOT IN (SELECT grantee, table_name, privilege_type
        FROM information_schema.role_table_grants WHERE table_schema = ${schemaName})
    ORDER BY 1, 2, 3`.execute(admin);
  const held = (role: string, name: string) => grants.filter(row => row.grantee === role && row.name === name)
    .map(row => row.privilege.replace(/\(.*\)$/, '')).filter((v, i, a) => a.indexOf(v) === i).sort();
  for (const [name, policy] of Object.entries(relationPolicies)) {
    for (const key of ['app', 'reporting', 'deletion'] as const) {
      const declared = policy[key].split(', ').filter(Boolean).map(item => item.replace(/\(.*\)$/, '')).sort();
      assert.deepEqual(held(databaseRoles[key], name), declared, `${databaseRoles[key]} on ${name}`);
    }
  }
  for (const privilege of grants.map(row => row.privilege)) assert.ok(!/TRUNCATE|REFERENCES|TRIGGER/.test(privilege));
});
