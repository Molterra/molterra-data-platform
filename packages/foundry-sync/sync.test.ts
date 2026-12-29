import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { createServer } from 'node:http';
import { after, before, test } from 'node:test';
import { sql, type Kysely } from 'kysely';
import {
  createOffer, databaseRoles, decideOffer, eraseParticipant, migrate, openDatabase, sweepRetention,
  type Database,
} from '../db/index.ts';
import { assertFoundrySyncEvent, FOUNDRY_SCHEMA_VERSION, type FoundrySyncEvent } from './contracts.ts';
import { dispatchNextFoundry, foundryOutboxAlerts, foundryOutboxStatus } from './dispatch.ts';
import { FoundryProjection } from './projection.ts';
import { createFoundryStreamSender, FoundryDeliveryError } from './transport.ts';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database before running Foundry sync tests.');

const admin = openDatabase(connectionString);
const schemaName = 'foundry_sync_test_' + randomUUID().replaceAll('-', '');
const opened: Kysely<Database>[] = [];
let owner: Kysely<Database>;
let app: Kysely<Database>;
let deletion: Kysely<Database>;
let foundrySync: Kysely<Database>;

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
  deletion = connect(schemaName, databaseRoles.deletion);
  foundrySync = connect(schemaName, databaseRoles.foundrySync);
});

after(async () => {
  try {
    await Promise.all(opened.map(db => db.destroy()));
    await sql`DROP SCHEMA IF EXISTS ${sql.id(schemaName)} CASCADE`.execute(admin);
  } finally {
    await admin.destroy();
  }
});

async function acceptSyntheticOffer(category: 'groceries' | 'transport' | 'dining' | 'other' = 'groceries', participantId = randomUUID()) {
  const offer = await createOffer(app, {
    participantId,
    sourceEventId: randomUUID(),
    rewardCents: 25,
    expiresAt: new Date(Date.now() + 3_600_000),
  });
  await decideOffer(app, { participantId, offerId: offer.id, decision: 'accept', category });
  return { participantId, offerId: offer.id };
}

test('end-to-end accept, HTTP stream publish, duplicate delivery, erasure tombstone and stale replay', async () => {
  const received: Array<{ path: string; auth: string | undefined; record: FoundrySyncEvent }> = [];
  const server = createServer((req, res) => {
    let body = '';
    req.on('data', chunk => { body += chunk; });
    req.on('end', () => {
      const parsed = JSON.parse(body) as { record: FoundrySyncEvent };
      received.push({ path: req.url ?? '', auth: req.headers.authorization, record: parsed.record });
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end('{}');
    });
  });
  await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  assert.ok(address && typeof address === 'object');

  try {
    const datasetRid = 'ri.foundry.main.dataset.synthetic-dev';
    const send = createFoundryStreamSender({
      origin: `http://127.0.0.1:${address.port}`,
      token: 'dev-test-token',
      datasetRid,
      branch: 'master',
      allowLoopbackHttp: true,
    });
    const projection = new FoundryProjection();

    const { participantId, offerId } = await acceptSyntheticOffer('groceries');
    assert.equal(await dispatchNextFoundry(foundrySync, async event => {
      await send(event);
      projection.ingest(event);
    }), 'sent');
    assert.equal(await dispatchNextFoundry(foundrySync, send), 'idle');

    assert.equal(received.length, 1);
    assert.equal(received[0].path, `/api/v2/highScale/streams/datasets/${encodeURIComponent(datasetRid)}/streams/master/publishRecord`);
    assert.equal(received[0].auth, 'Bearer dev-test-token');
    const upsert = received[0].record;
    assert.equal(upsert.operation, 'upsert');
    assert.equal(upsert.recordId, offerId);
    assert.equal(upsert.seq, 1);
    assert.equal(upsert.schemaVersion, FOUNDRY_SCHEMA_VERSION);
    assert.equal(upsert.value, 'groceries');
    assert.ok(!('participantId' in upsert));
    assert.equal(projection.activeCount(), 1);

    // Duplicate delivery leaves the count at 1.
    projection.ingest(upsert);
    assert.equal(projection.activeCount(), 1);

    // Whole-account erasure atomically enqueues a delete tombstone with seq = 2.
    await eraseParticipant(deletion, participantId);
    assert.equal(await dispatchNextFoundry(foundrySync, async event => {
      await send(event);
      projection.ingest(event);
    }), 'sent');

    assert.equal(received.length, 2);
    const tombstone = received[1].record;
    assert.equal(tombstone.operation, 'delete');
    assert.equal(tombstone.recordId, offerId);
    assert.equal(tombstone.seq, 2);
    assert.equal(projection.activeCount(), 0);

    // Replaying the original upsert after erasure cannot resurrect the deleted record.
    projection.ingest(upsert);
    assert.equal(projection.activeCount(), 0);
  } finally {
    await new Promise<void>(resolve => server.close(() => resolve()));
  }
});

test('erasure before dispatch supersedes the unsent upsert and publishes only the delete tombstone', async () => {
  const { participantId, offerId } = await acceptSyntheticOffer('dining');
  await eraseParticipant(deletion, participantId);

  const delivered: FoundrySyncEvent[] = [];
  while (await dispatchNextFoundry(foundrySync, async event => { delivered.push(event); }) !== 'idle');

  assert.equal(delivered.length, 1);
  assert.equal(delivered[0].operation, 'delete');
  assert.equal(delivered[0].recordId, offerId);
  assert.equal(delivered[0].seq, 2);

  const rows = await owner.selectFrom('foundry_outbox')
    .select(['operation', 'sent_at', 'superseded_at'])
    .where('record_id', '=', offerId)
    .orderBy('seq')
    .execute();
  assert.equal(rows.length, 2);
  assert.equal(rows[0].operation, 'upsert');
  assert.equal(rows[0].sent_at, null);
  assert.ok(rows[0].superseded_at instanceof Date);
  assert.equal(rows[1].operation, 'delete');
  assert.ok(rows[1].sent_at instanceof Date);
  assert.equal(rows[1].superseded_at, null);
});

test('delete tombstones always dispatch before pending upserts', async () => {
  const first = await acceptSyntheticOffer('transport');
  const second = await acceptSyntheticOffer('groceries');
  // Erase the second participant so a tombstone competes with the first participant's older upsert.
  await eraseParticipant(deletion, second.participantId);

  const order: Array<{ operation: string; recordId: string }> = [];
  while (await dispatchNextFoundry(foundrySync, async event => {
    order.push({ operation: event.operation, recordId: event.recordId });
  }) !== 'idle');

  assert.equal(order.length, 2);
  assert.deepEqual(order[0], { operation: 'delete', recordId: second.offerId });
  assert.deepEqual(order[1], { operation: 'upsert', recordId: first.offerId });
});

test('retention sweep emits a delete tombstone for expired contributions and removes them from projection', async () => {
  const projection = new FoundryProjection();
  const { offerId } = await acceptSyntheticOffer('groceries');
  assert.equal(await dispatchNextFoundry(foundrySync, async event => { projection.ingest(event); }), 'sent');
  assert.equal(projection.activeCount(), 1);

  // Backdate delete_after as schema owner (via trigger-safe test simulation: drop & re-enable or use past expiry).
  await owner.transaction().execute(async tx => {
    await sql`ALTER TABLE contributions DISABLE TRIGGER contributions_immutable`.execute(tx);
    await sql`UPDATE contributions SET delete_after = clock_timestamp() - interval '1 minute' WHERE offer_id = ${offerId}`.execute(tx);
    await sql`ALTER TABLE contributions ENABLE TRIGGER contributions_immutable`.execute(tx);
  });

  const sweep = await sweepRetention(deletion);
  assert.ok(sweep.deleted >= 1n);

  const delivered: FoundrySyncEvent[] = [];
  assert.equal(await dispatchNextFoundry(foundrySync, async event => {
    delivered.push(event);
    projection.ingest(event);
  }), 'sent');

  assert.equal(delivered.length, 1);
  assert.equal(delivered[0].operation, 'delete');
  assert.equal(delivered[0].recordId, offerId);
  assert.equal(delivered[0].seq, 2);
  assert.equal(projection.activeCount(), 0);
});

test('transient delivery failures defer with backoff and retry with the same event identity', async () => {
  const { offerId } = await acceptSyntheticOffer('other');
  const seenIds: string[] = [];
  let fail = true;

  const outcome1 = await dispatchNextFoundry(foundrySync, async event => {
    seenIds.push(event.eventId);
    if (fail) throw new FoundryDeliveryError('http_transient', 'Foundry unavailable', 503);
  });
  assert.equal(outcome1, 'deferred');

  const status = await foundryOutboxStatus(foundrySync);
  assert.equal(status.deferredRows, 1n);
  assert.ok(foundryOutboxAlerts(status).some(msg => msg.includes('deferred')));

  // Make the deferred row due immediately and retry.
  await owner.updateTable('foundry_outbox')
    .set({ next_attempt_at: new Date(Date.now() - 1000) })
    .where('record_id', '=', offerId)
    .execute();

  fail = false;
  const outcome2 = await dispatchNextFoundry(foundrySync, async event => {
    seenIds.push(event.eventId);
  });
  assert.equal(outcome2, 'sent');
  assert.equal(seenIds.length, 2);
  assert.equal(seenIds[0], seenIds[1]);
});

test('a second dispatcher skips the in-flight owner and can deliver for a different participant', async () => {
  const first = await acceptSyntheticOffer();
  const next = await acceptSyntheticOffer('other', first.participantId);
  const independent = await acceptSyntheticOffer();
  const delivered: string[] = [];
  const collect = async (event: FoundrySyncEvent) => { delivered.push(event.recordId); };
  const outcomes: string[] = [];
  outcomes.push(await dispatchNextFoundry(foundrySync, async event => {
    await collect(event);
    outcomes.push(await dispatchNextFoundry(foundrySync, collect));
    outcomes.push(await dispatchNextFoundry(foundrySync, collect));
  }));
  outcomes.push(await dispatchNextFoundry(foundrySync, collect));
  assert.deepEqual(outcomes, ['sent', 'idle', 'sent', 'sent']);
  assert.deepEqual(delivered, [first.offerId, independent.offerId, next.offerId]);
});

test('a malformed local projection defers for correction without contacting the sender', async () => {
  const id = randomUUID();
  const participant = randomUUID();
  await owner.transaction().execute(async tx => {
    await tx.insertInto('participants').values({ id: participant }).execute();
    await tx.insertInto('offers').values({
      id, participant_id: participant, source_event_id: randomUUID(), analytics_id: randomUUID(),
      terms_version: 'v1', recipient: '   ', purpose: 'test', permitted_field: 'purchase_category',
      retention_days: 30, reward_cents: 25, currency: 'USD', expires_at: new Date(Date.now() + 60000),
    }).execute();
    await tx.insertInto('offer_decisions').values({ offer_id: id, decision: 'accept' }).execute();
    await tx.insertInto('contributions').values({
      offer_id: id, category: 'other', delete_after: new Date(Date.now() + 60000),
    }).execute();
    await tx.insertInto('reward_transfers').values({
      offer_id: id, credit_participant_id: participant, amount_cents: 25, currency: 'USD',
    }).execute();
    await tx.insertInto('foundry_outbox').values({
      id: randomUUID(), record_id: id, participant_id: participant, seq: 1, operation: 'upsert', field: 'purchase_category',
    }).execute();
  });
  let sent = false;
  assert.equal(await dispatchNextFoundry(foundrySync, async () => { sent = true; }), 'deferred');
  assert.equal(sent, false);
  const row = await owner.selectFrom('foundry_outbox').select(['last_error_code', 'next_attempt_at'])
    .where('record_id', '=', id).executeTakeFirstOrThrow();
  assert.equal(row.last_error_code, 'invalid_event');
  assert.ok(row.next_attempt_at.getTime() > Date.now() + 3500000);
  await eraseParticipant(deletion, participant);
  assert.equal(await dispatchNextFoundry(foundrySync, async () => {}), 'sent');
});

test('single-writer role boundaries prevent Foundry sync from mutating operational data and app from reading categories', async () => {
  const denied = /permission denied/;
  await assert.rejects(foundrySync.selectFrom('contributions').selectAll().execute(), denied);
  await assert.rejects(foundrySync.selectFrom('offers').selectAll().execute(), denied);
  await assert.rejects(foundrySync.selectFrom('reward_transfers').selectAll().execute(), denied);
  await assert.rejects(foundrySync.selectFrom('participant_identities').selectAll().execute(), denied);
  await assert.rejects(foundrySync.deleteFrom('foundry_outbox').execute(), denied);
  await assert.rejects(app.selectFrom('foundry_outbox').selectAll().execute(), denied);
  await assert.rejects(app.selectFrom('contributions').selectAll().execute(), denied);

  // Even schema owner cannot delete rows from foundry_outbox or insert an upsert outside an accept transaction.
  const { participantId, offerId } = await acceptSyntheticOffer('groceries');
  await assert.rejects(app.insertInto('foundry_outbox').values({
    id: randomUUID(), record_id: offerId, participant_id: participantId, seq: 2, operation: 'delete',
  }).execute(), /authorized deletion routines/);
  await assert.rejects(owner.deleteFrom('foundry_outbox').where('record_id', '=', offerId).execute(), /cannot be deleted/);
  await assert.rejects(owner.insertInto('foundry_outbox').values({
    id: randomUUID(), record_id: offerId, participant_id: participantId, seq: 99, operation: 'upsert',
  }).execute(), /queued only with its acceptance/);

  // Drain the test row so later tests start clean.
  while (await dispatchNextFoundry(foundrySync, async () => {}) !== 'idle');
});

test('allowlist validation rejects any unexpected identity or receipt fields', () => {
  const base = {
    schemaVersion: FOUNDRY_SCHEMA_VERSION,
    eventId: randomUUID(),
    recordId: randomUUID(),
    seq: 1,
    field: 'purchase_category',
    operation: 'upsert',
    termsVersion: 'purchase-category-v1',
    recipient: 'Molterra',
    purpose: 'First-party purchase category research',
    retainUntil: new Date(Date.now() + 86_400_000).toISOString(),
    value: 'groceries',
  };
  assert.doesNotThrow(() => assertFoundrySyncEvent(base));
  assert.throws(() => assertFoundrySyncEvent({ ...base, participantId: randomUUID() }), /Unexpected fields/);
  assert.throws(() => assertFoundrySyncEvent({ ...base, rawReceipt: 'milk $4.99' }), /Unexpected fields/);
  assert.throws(() => assertFoundrySyncEvent({ ...base, amountCents: 25 }), /Unexpected fields/);
  assert.throws(() => createFoundryStreamSender({
    origin: 'http://molterra.palantirfoundry.com',
    token: 't',
    datasetRid: 'ri.foundry.main.dataset.1',
  }), /HTTPS/);
});

test('invalid and historical queries cannot make expired records visible, and HTTP 425 can retry', async () => {
  const projection = new FoundryProjection();
  const record: FoundrySyncEvent = {
    eventId: randomUUID(), recordId: randomUUID(), seq: 1, field: 'purchase_category', operation: 'upsert',
    schemaVersion: FOUNDRY_SCHEMA_VERSION, recipient: 'Molterra', termsVersion: 'v1', purpose: 'test',
    retainUntil: new Date(Date.now() - 1000).toISOString(), value: 'other',
  };
  projection.ingest(record);
  const query = { field: record.field, purpose: record.purpose, minCount: 1 };
  assert.equal(projection.activeCount(new Date(0)), 0);
  assert.equal(projection.activeCount(new Date(NaN)), 0);
  assert.deepEqual(projection.aggregate({ ...query, asOf: new Date(0) }), { status: 'withheld', reason: 'below_threshold' });
  assert.deepEqual(projection.aggregate({ ...query, asOf: new Date(NaN) }), { status: 'withheld', reason: 'invalid_query' });
  const send = createFoundryStreamSender({ origin: 'https://example.invalid', token: 'fixture', datasetRid: 'test' },
    async () => new Response(null, { status: 425 }));
  await assert.rejects(send(record), (err: unknown) => err instanceof FoundryDeliveryError && err.reason === 'http_transient');
});

test('threshold-gated aggregate readback releases at threshold and withholds after erasure', async () => {
  const projection = new FoundryProjection();
  const participants: string[] = [];
  for (let i = 0; i < 5; i++) {
    const { participantId } = await acceptSyntheticOffer(i < 3 ? 'groceries' : 'dining');
    participants.push(participantId);
  }
  while (await dispatchNextFoundry(foundrySync, async event => { projection.ingest(event); }) !== 'idle');

  const released = projection.aggregate({
    field: 'purchase_category',
    purpose: 'First-party purchase category research',
    minCount: 5,
  });
  assert.equal(released.status, 'released');
  assert.equal(released.count, 5);
  assert.deepEqual(released.byCategory, { groceries: 3, dining: 2 });

  // Erasing one participant drops the cohort to 4 (< 5), withholding the aggregate immediately.
  await eraseParticipant(deletion, participants[0]);
  while (await dispatchNextFoundry(foundrySync, async event => { projection.ingest(event); }) !== 'idle');

  const withheld = projection.aggregate({
    field: 'purchase_category',
    purpose: 'First-party purchase category research',
    minCount: 5,
  });
  assert.deepEqual(withheld, { status: 'withheld', reason: 'below_threshold' });
});

test('foundryOutboxAlerts evaluates upsert and delete lag independently', () => {
  // An older upsert (400s) with a fresh delete (5s) must not trigger a false delete-lag alert.
  assert.deepEqual(foundryOutboxAlerts({
    pendingUpserts: 1n,
    pendingDeletes: 1n,
    oldestPendingSeconds: 400n,
    oldestPendingUpsertSeconds: 400n,
    oldestPendingDeleteSeconds: 5n,
    deferredRows: 0n,
  }, 300), []);

  // An overdue delete (1500s) with a fresh upsert (10s) must alert only on deletes, not upserts.
  const alerts = foundryOutboxAlerts({
    pendingUpserts: 1n,
    pendingDeletes: 1n,
    oldestPendingSeconds: 1500n,
    oldestPendingUpsertSeconds: 10n,
    oldestPendingDeleteSeconds: 1500n,
    deferredRows: 0n,
  }, 300);
  assert.equal(alerts.length, 1);
  assert.match(alerts[0], /delete tombstone/);
});
