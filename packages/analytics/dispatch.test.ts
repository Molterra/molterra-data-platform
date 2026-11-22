import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { after, before, test } from 'node:test';
import { sql, type Kysely } from 'kysely';
import { analyticsEventsV1 } from '../contracts/analytics.ts';
import { createOffer, migrate, openDatabase, setAnalyticsConsent, type Database } from '../db/index.ts';
import { dispatchNext } from './dispatch.ts';
import { posthogSender, type CaptureEvent } from './transport.ts';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database for dispatcher tests.');
const admin = openDatabase(connectionString);
const schemaName = 'dispatch_test_' + randomUUID().replaceAll('-', '');
let db: Kysely<Database>;

before(async () => {
  await sql`CREATE SCHEMA ${sql.id(schemaName)}`.execute(admin);
  const connection = new URL(connectionString);
  const options = connection.searchParams.get('options') ?? '';
  connection.searchParams.set('options', (options + ' -c search_path=' + schemaName).trim());
  db = openDatabase(connection.toString());
  await migrate(db);
});

after(async () => {
  try {
    if (db) await db.destroy();
    await sql`DROP SCHEMA IF EXISTS ${sql.id(schemaName)} CASCADE`.execute(admin);
  } finally {
    await admin.destroy();
  }
});

async function newOffer() {
  const participantId = randomUUID();
  await setAnalyticsConsent(db, participantId, true);
  return await createOffer(db, {
    participantId, sourceEventId: randomUUID(), rewardCents: 25, expiresAt: new Date(Date.now() + 3_600_000),
  });
}

function databaseTime() {
  return db.selectNoFrom(sql<Date>`clock_timestamp()`.as('now')).executeTakeFirstOrThrow();
}

test('the migrated outbox constraint accepts the versioned analytics vocabulary', async () => {
  const { rows } = await sql<{ definition: string }>`
    SELECT pg_get_constraintdef(oid) AS definition FROM pg_constraint
    WHERE conrelid = 'analytics_outbox'::regclass AND conname = 'analytics_outbox_event_check'
  `.execute(db);
  assert.equal(rows.length, 1);
  const names = Array.from(rows[0].definition.matchAll(/'([^']+)'/g), match => match[1]);
  assert.deepEqual(names.sort(), [...analyticsEventsV1].sort());
});

test('delivery diagnostics classify HTTP errors without logging payloads or thrown messages', async t => {
  const warning = t.mock.method(console, 'warn', () => {});
  for (const [status, reason, delay] of [
    [401, 'http_rejected', 3600], [429, 'http_transient', 5], [503, 'http_transient', 5], [0, 'sender_failure', 5],
  ] as const) {
    const offer = await newOffer();
    const sender = posthogSender('phc_fixture', async () => {
      if (status === 0) throw new Error('private error detail');
      return new Response('private response body', { status });
    });
    assert.equal(await dispatchNext(db, sender), 'deferred');
    assert.deepEqual(warning.mock.calls.at(-1)?.arguments, [
      'Analytics delivery deferred', { reason, status: status || undefined, attempt: 1, retryInSeconds: delay },
    ]);
    await setAnalyticsConsent(db, offer.participantId, false);
  }
});

test('retry backs off, preserves the event ID and timestamp, then marks the delivered row', async () => {
  const offer = await newOffer();
  const deliveries: CaptureEvent[] = [];
  const fail = async (event: CaptureEvent) => {
    deliveries.push(event);
    throw new Error('test sender unavailable');
  };
  for (const [attempt, delayMs] of [[1, 5000], [2, 10000]] as const) {
    const beforeFailure = await databaseTime();
    assert.equal(await dispatchNext(db, fail), 'deferred');
    const row = await db.selectFrom('analytics_outbox').selectAll()
      .where('analytics_id', '=', offer.analyticsId).executeTakeFirstOrThrow();
    const afterFailure = await databaseTime();
    assert.equal(row.attempts, attempt);
    assert.equal(row.sent_at, null);
    assert.ok(row.next_attempt_at.getTime() >= beforeFailure.now.getTime() + delayMs);
    assert.ok(row.next_attempt_at.getTime() <= afterFailure.now.getTime() + delayMs);
    assert.equal(await dispatchNext(db, fail), 'idle');
    assert.equal(deliveries.length, attempt);
    await db.updateTable('analytics_outbox').set({ next_attempt_at: sql<Date>`now()` }).where('id', '=', row.id).execute();
  }
  assert.equal(await dispatchNext(db, async row => { deliveries.push(row); }), 'sent');
  assert.equal(await dispatchNext(db, fail), 'idle');
  const persisted = await db.selectFrom('analytics_outbox').selectAll()
    .where('analytics_id', '=', offer.analyticsId).executeTakeFirstOrThrow();
  const expected = { id: persisted.id, analytics_id: offer.analyticsId, event: 'offer_created', occurred_at: persisted.occurred_at };
  assert.deepEqual(deliveries, [expected, expected, expected]);
  assert.equal(persisted.attempts, 3);
  assert.ok(persisted.sent_at instanceof Date);
});

test('revoking consent before dispatch prevents delivery, including after consent is restored', async () => {
  const offer = await newOffer();
  await setAnalyticsConsent(db, offer.participantId, false);
  let calls = 0;
  const capture = async () => { calls++; };
  assert.equal(await dispatchNext(db, capture), 'idle');
  await setAnalyticsConsent(db, offer.participantId, true);
  assert.equal(await dispatchNext(db, capture), 'idle');
  assert.equal(calls, 0);
});

test('parallel workers skip an in-flight participant and deliver each event once', async () => {
  const offers = [await newOffer(), await newOffer()];
  const deliveries: string[] = [];
  let markEntered!: () => void;
  let openGate!: () => void;
  const entered = new Promise<void>(resolve => { markEntered = resolve; });
  const gate = new Promise<void>(resolve => { openGate = resolve; });
  const first = dispatchNext(db, async row => {
    deliveries.push(row.analytics_id);
    markEntered();
    await gate;
  });
  try {
    await Promise.race([entered, first.then(() => { throw new Error('First worker never reached the sender'); })]);
    const capture = async (row: CaptureEvent) => { deliveries.push(row.analytics_id); };
    assert.equal(await dispatchNext(db, capture), 'sent');
    assert.equal(await dispatchNext(db, capture), 'idle');
  } finally {
    openGate();
    assert.equal(await first, 'sent');
  }
  assert.deepEqual(deliveries.sort(), offers.map(offer => offer.analyticsId).sort());
  assert.equal(await dispatchNext(db, async () => assert.fail('An acknowledged event was retried')), 'idle');
});
