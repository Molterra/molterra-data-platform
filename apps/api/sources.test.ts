import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { request } from 'node:http';
import { after, before, test } from 'node:test';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import { decideOffer, getOffer, listOffers, migrate, openDatabase, resolveParticipant, StoreError } from '../../packages/db/index.ts';
import type { Database } from '../../packages/db/index.ts';
import { linkSource, purgeSourceDeliveries, recordPurchase, recordRefund, sourceHealth, unlinkSource } from '../../packages/db/sources.ts';
import { fixtureConfig, findSentinel, signFixture, squareFixture } from '../../packages/sources/fixtures/index.ts';
import type { FixtureChange } from '../../packages/sources/fixtures/index.ts';
import { sourceReference, squareSignatureHeader, squareSubjectRef } from '../../packages/sources/square.ts';
import { relayPath, relaySignatureHeader, relayTimestampHeader } from '../../packages/sources/relay.ts';
import { createMerchantServer, squareWebhookPath } from '../merchant/square.ts';
import { createSourceServer } from './sources.ts';
import { createConsumerServer } from './server.ts';

const connection = process.env.DATABASE_URL;
if (!connection) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database before running intake tests.');
const admin = openDatabase(connection);
const schema = 'source_intake_test_' + randomUUID().replaceAll('-', '');
let db: Kysely<Database>;
let server: ReturnType<typeof createSourceServer>;
let merchant: ReturnType<typeof createMerchantServer>;
let port = 0;
let relayOrigin: string;
const relayKey = 'separate-relay-key-for-local-fixtures';
const eligiblePurchases = new Map<string, string>();
const linkedCustomers = new Set<string>();

before(async () => {
  await sql`create schema ${sql.id(schema)}`.execute(admin);
  const url = new URL(connection);
  url.searchParams.set('options', ((url.searchParams.get('options') ?? '') + ' -c search_path=' + schema).trim());
  db = openDatabase(url.toString());
  await migrate(db);
  server = createSourceServer(db, { relayKey, rewardCents: 25, offerTtlMs: 24 * 3_600_000 });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address === 'object');
  relayOrigin = 'http://127.0.0.1:' + address.port;
  merchant = createMerchantServer({
    square: fixtureConfig, relayUrl: relayOrigin + relayPath, relayKey,
    eligibleSubjectForPurchase: purchaseRef => eligiblePurchases.get(purchaseRef),
  });
  merchant.listen(0, '127.0.0.1');
  await once(merchant, 'listening');
  const edge = merchant.address();
  assert.ok(edge && typeof edge === 'object');
  port = edge.port;
});

after(async () => {
  try {
    await new Promise<void>(resolve => merchant.close(() => resolve()));
    await new Promise<void>(resolve => server.close(() => resolve()));
    await db.destroy();
    await sql`drop schema if exists ${sql.id(schema)} cascade`.execute(admin);
  } finally {
    await admin.destroy();
  }
});

interface Reply { status: number; body: { outcome?: string; reason?: string; error?: string } }

function deliver(body: Buffer, signature: string | null = signFixture(body), path = squareWebhookPath): Promise<Reply> {
  return new Promise((resolve, reject) => {
    const headers: Record<string, string> = { 'Content-Type': 'application/json' };
    if (signature !== null) headers[squareSignatureHeader] = signature;
    const req = request({ hostname: '127.0.0.1', port, path, method: 'POST', headers }, res => {
      let text = '';
      res.setEncoding('utf8').on('data', chunk => { text += chunk; });
      res.once('end', () => {
        try { resolve({ status: res.statusCode ?? 0, body: JSON.parse(text) }); } catch (error) { reject(error); }
      });
    });
    req.on('error', reject).end(body);
  });
}

const outcome = (reply: Reply) => reply.status + ' ' + (reply.body.outcome ?? 'error') + ':' + (reply.body.reason ?? reply.body.error);

/** A distinct synthetic payment and event; timestamps are current so the late-delivery filter passes. */
function registerCheckout(paymentId: string, customerId: string): void {
  const purchaseRef = sourceReference(fixtureConfig.referenceKey, 'square', 'payment', fixtureConfig.merchantId, paymentId);
  eligiblePurchases.set(purchaseRef, squareSubjectRef(fixtureConfig, customerId));
}

function purchase(paymentId: string, change: FixtureChange = {}) {
  if (change.customerId && linkedCustomers.has(change.customerId)) registerCheckout(paymentId, change.customerId);
  return squareFixture('square-payment-completed', { eventId: randomUUID(), createdAt: new Date(), paymentId, ...change });
}
function refund(paymentId: string, change: FixtureChange = {}) {
  return squareFixture('square-refund-completed', { eventId: randomUUID(), createdAt: new Date(), paymentId, ...change });
}

async function enrolled(customerId = 'CUST' + randomUUID().replaceAll('-', '').toUpperCase(), participantId: string = randomUUID()) {
  await linkSource(db, { participantId, source: 'square', subjectRef: squareSubjectRef(fixtureConfig, customerId) });
  // The fixture checkout takes place after the merchant and participant completed linking.
  await sql`UPDATE source_links SET linked_at = clock_timestamp() - interval '1 minute'
    WHERE participant_id = ${participantId}`.execute(db);
  linkedCustomers.add(customerId);
  return { participantId, customerId };
}

async function offersFor(participantId: string) {
  return db.selectFrom('offers').select(['id', 'reward_cents']).where('participant_id', '=', participantId).execute();
}

async function transfersFor(participantId: string) {
  return db.selectFrom('reward_transfers').select('amount_cents').where('credit_participant_id', '=', participantId).execute();
}

test('unsigned, forged and oversized deliveries are rejected before anything is stored', async () => {
  const body = squareFixture('square-payment-completed', { createdAt: new Date() });
  assert.equal(outcome(await deliver(body, null)), '401 error:invalid_signature');
  assert.equal(outcome(await deliver(body, signFixture(body, { ...fixtureConfig, signatureKey: 'forged' }))), '401 error:invalid_signature');
  assert.equal(outcome(await deliver(Buffer.from(body.toString().replace('COMPLETED', 'COMPLETED ')), signFixture(body))), '401 error:invalid_signature');
  assert.equal(outcome(await deliver(Buffer.alloc(70_000, 0x20))), '413 error:too_large');
  const garbage = Buffer.from('not json');
  assert.equal(outcome(await deliver(garbage)), '400 error:malformed');
  assert.deepEqual(await db.selectFrom('source_deliveries').selectAll().execute(), []);
  assert.deepEqual(await db.selectFrom('source_health_counts').selectAll().execute(), []);
});

test('hosted intake exposes only the authenticated opaque relay', async () => {
  const raw = squareFixture('square-payment-completed', { createdAt: new Date() }).toString();
  const direct = await fetch(relayOrigin + squareWebhookPath, { method: 'POST', body: raw });
  assert.equal(direct.status, 404);
  for (const [body, expected] of [['{}', 401], [raw, 413]] as const) {
    const forged = await fetch(relayOrigin + relayPath, { method: 'POST', body, headers: {
      [relayTimestampHeader]: String(Date.now()), [relaySignatureHeader]: '0'.repeat(64),
    } });
    assert.equal(forged.status, expected);
  }
  assert.deepEqual(await db.selectFrom('source_deliveries').selectAll().execute(), []);
});

test('a signed receipt-ready purchase creates one offer; replays and repeated updates create none', async () => {
  const { participantId, customerId } = await enrolled();
  const paymentId = 'PAY' + randomUUID().replaceAll('-', '');
  const first = purchase(paymentId, { customerId });
  // Square retries the same delivery; the payment also emits further payment.updated events.
  const replies = await Promise.all([
    deliver(first), deliver(first), deliver(first), deliver(purchase(paymentId, { customerId })), deliver(purchase(paymentId, { customerId })),
  ]);
  const outcomes = replies.map(outcome).sort();
  assert.deepEqual(outcomes, [
    '200 accepted:offer_created', '200 duplicate:delivery', '200 duplicate:delivery', '200 duplicate:purchase', '200 duplicate:purchase',
  ]);
  const offers = await offersFor(participantId);
  assert.equal(offers.length, 1);
  const offer = await getOffer(db, participantId, offers[0]!.id);
  assert.deepEqual([offer.status, offer.rewardCents, offer.terms.fields], ['pending', 25, ['purchase_category']]);
  assert.ok(offer.expiresAt.getTime() - Date.now() > 23 * 3_600_000);

  // An APPROVED (not yet completed) update for another payment is discarded, then the completion is offered.
  const later = 'PAY' + randomUUID().replaceAll('-', '');
  const approved = squareFixture('square-payment-approved', { eventId: randomUUID(), createdAt: new Date(), paymentId: later, customerId });
  assert.equal(outcome(await deliver(approved)), '200 ignored:not_completed');
  assert.equal(outcome(await deliver(purchase(later, { customerId }))), '200 accepted:offer_created');
  assert.equal((await offersFor(participantId)).length, 2);
});

test('accepted offers credit once; a later refund keeps the single credit and never re-offers', async () => {
  const { participantId, customerId } = await enrolled();
  const paymentId = 'PAY' + randomUUID().replaceAll('-', '');
  assert.equal(outcome(await deliver(purchase(paymentId, { customerId }))), '200 accepted:offer_created');
  const [offer] = await offersFor(participantId);
  assert.ok(offer);
  const accept = { participantId, offerId: offer.id, decision: 'accept', category: 'groceries' } as const;
  await Promise.all([decideOffer(db, accept), decideOffer(db, accept)]);
  const refundBody = refund(paymentId);
  assert.equal(outcome(await deliver(refundBody)), '200 ignored:refund_after_decision');
  assert.equal(outcome(await deliver(refundBody)), '200 duplicate:delivery');
  assert.equal(outcome(await deliver(refund(paymentId))), '200 duplicate:refund');
  assert.equal(outcome(await deliver(purchase(paymentId, { customerId }))), '200 duplicate:purchase');
  assert.equal((await getOffer(db, participantId, offer.id)).status, 'accepted');
  assert.deepEqual(await transfersFor(participantId), [{ amount_cents: 25 }]);
});

test('a refund withdraws a pending offer, which then cannot be accepted or credited', async () => {
  const { participantId, customerId } = await enrolled();
  const paymentId = 'PAY' + randomUUID().replaceAll('-', '');
  assert.equal(outcome(await deliver(purchase(paymentId, { customerId }))), '200 accepted:offer_created');
  const failed = squareFixture('square-refund-failed', { eventId: randomUUID(), createdAt: new Date(), paymentId });
  assert.equal(outcome(await deliver(failed)), '200 ignored:refund_not_effective');
  assert.equal(outcome(await deliver(refund(paymentId))), '200 accepted:offer_withdrawn');
  const [offer] = await offersFor(participantId);
  assert.ok(offer);
  assert.equal((await getOffer(db, participantId, offer.id)).status, 'withdrawn');
  assert.deepEqual((await listOffers(db, participantId)).map(o => o.status), ['withdrawn']);
  await assert.rejects(decideOffer(db, { participantId, offerId: offer.id, decision: 'accept', category: 'dining' }),
    (error: unknown) => error instanceof StoreError && error.code === 'withdrawn');
  assert.equal(outcome(await deliver(purchase(paymentId, { customerId }))), '200 duplicate:purchase');
  assert.deepEqual(await transfersFor(participantId), []);
  await assert.rejects(db.deleteFrom('offer_withdrawals').where('offer_id', '=', offer.id).execute(), /immutable/);
});

test('a webhook URL registered with a query string still reaches intake', async () => {
  const { participantId, customerId } = await enrolled();
  const body = purchase('PAY' + randomUUID().replaceAll('-', ''), { customerId });
  assert.equal(outcome(await deliver(body, signFixture(body), squareWebhookPath + '?pilot=1')), '200 accepted:offer_created');
  assert.equal((await offersFor(participantId)).length, 1);
});

test('a refund after an offer expired unanswered leaves it expired', async () => {
  const { participantId, customerId } = await enrolled();
  const purchaseRef = randomUUID();
  const created = await recordPurchase(db, {
    source: 'square', deliveryRef: randomUUID(), purchaseRef, subjectRef: squareSubjectRef(fixtureConfig, customerId),
    occurredAt: new Date(), paymentCreatedAt: new Date(), rewardCents: 25, offerTtlMs: 1_000,
  });
  assert.ok(created.outcome === 'accepted');
  await new Promise(resolve => setTimeout(resolve, 1_200));
  const refunded = await recordRefund(db, { source: 'square', deliveryRef: randomUUID(), purchaseRef });
  assert.equal(refunded.outcome + ':' + refunded.reason, 'ignored:refund_after_expiry');
  assert.equal((await getOffer(db, participantId, created.offerId)).status, 'expired');
  assert.deepEqual(await db.selectFrom('offer_withdrawals').selectAll().where('offer_id', '=', created.offerId).execute(), []);
});

test('a refund that arrives before its payment signal prevents the offer', async () => {
  const { participantId, customerId } = await enrolled();
  const paymentId = 'PAY' + randomUUID().replaceAll('-', '');
  registerCheckout(paymentId, customerId);
  assert.equal(outcome(await deliver(refund(paymentId))), '200 ignored:refund_without_offer');
  assert.equal(outcome(await deliver(purchase(paymentId, { customerId }))), '200 ignored:refunded');
  assert.deepEqual(await offersFor(participantId), []);
});

test('a refund racing an acceptance yields either a withdrawal or one credit, never both', async () => {
  for (let i = 0; i < 5; i++) {
    const { participantId, customerId } = await enrolled();
    const paymentId = 'PAY' + randomUUID().replaceAll('-', '');
    await deliver(purchase(paymentId, { customerId }));
    const [offer] = await offersFor(participantId);
    assert.ok(offer);
    const [decision, reply] = await Promise.allSettled([
      decideOffer(db, { participantId, offerId: offer.id, decision: 'accept', category: 'other' }), deliver(refund(paymentId)),
    ]);
    assert.ok(reply.status === 'fulfilled');
    const status = (await getOffer(db, participantId, offer.id)).status;
    const credits = (await transfersFor(participantId)).length;
    if (status === 'withdrawn') {
      assert.equal(outcome(reply.value), '200 accepted:offer_withdrawn');
      assert.ok(decision.status === 'rejected');
      assert.equal(credits, 0);
    } else {
      assert.equal(status, 'accepted');
      assert.equal(outcome(reply.value), '200 ignored:refund_after_decision');
      assert.equal(credits, 1);
    }
  }
});

test('unenrolled and disconnected shoppers get no offer and leave no purchase record', async () => {
  const before = await db.selectFrom('source_purchases').select(sql<string>`count(*)`.as('n')).executeTakeFirstOrThrow();
  assert.equal(outcome(await deliver(purchase('PAY' + randomUUID().replaceAll('-', ''), { customerId: 'CUSTSANDBOXOTHER' }))), '200 ignored:unlinked');
  assert.equal(outcome(await deliver(purchase('PAY' + randomUUID().replaceAll('-', ''), { customerId: null }))), '200 ignored:no_customer');
  assert.equal(outcome(await deliver(purchase('PAY' + randomUUID().replaceAll('-', ''), { merchantId: 'OTHERMERCHANT' }))), '200 ignored:merchant');
  const { participantId, customerId } = await enrolled();
  assert.equal(await unlinkSource(db, participantId, 'square'), 1);
  assert.equal(outcome(await deliver(purchase('PAY' + randomUUID().replaceAll('-', ''), { customerId }))), '200 ignored:unlinked');
  assert.deepEqual(await offersFor(participantId), []);
  const after = await db.selectFrom('source_purchases').select(sql<string>`count(*)`.as('n')).executeTakeFirstOrThrow();
  assert.equal(after.n, before.n);
  const other = randomUUID();
  const subjectRef = squareSubjectRef(fixtureConfig, 'CUSTSHARED');
  await linkSource(db, { participantId: other, source: 'square', subjectRef });
  await assert.rejects(linkSource(db, { participantId: randomUUID(), source: 'square', subjectRef }),
    (error: unknown) => error instanceof StoreError && error.code === 'conflict');
});

test('a store failure answers 503 so Square retries, and the retry creates the offer once', async () => {
  const { participantId, customerId } = await enrolled();
  const body = purchase('PAY' + randomUUID().replaceAll('-', ''), { customerId });
  await sql`CREATE FUNCTION reject_test_offer() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN RAISE EXCEPTION 'simulated store failure'; END; $$`.execute(db);
  await sql`CREATE TRIGGER simulate_offer_failure BEFORE INSERT ON offers FOR EACH ROW EXECUTE FUNCTION reject_test_offer()`.execute(db);
  try {
    assert.equal(outcome(await deliver(body)), '503 error:service_unavailable');
  } finally {
    await sql`DROP TRIGGER simulate_offer_failure ON offers`.execute(db);
    await sql`DROP FUNCTION reject_test_offer()`.execute(db);
  }
  assert.equal(outcome(await deliver(body)), '200 accepted:offer_created');
  assert.equal(outcome(await deliver(body)), '200 duplicate:delivery');
  assert.equal((await offersFor(participantId)).length, 1);
});

test('source health reports accepted, rejected, duplicate and ignored counts, last-seen times and offer latency', async () => {
  const health = await sourceHealth(db, 'square');
  const reasons = health.reasons;
  const sum = (outcomeName: string) => Object.entries(reasons)
    .filter(([key]) => key.startsWith(outcomeName + '.')).reduce((total, [, n]) => total + n, 0);
  for (const name of ['accepted', 'duplicate', 'ignored', 'rejected'] as const) assert.equal(health[name], sum(name));
  assert.equal(reasons['rejected.invalid_signature'], 1);
  assert.equal(reasons['rejected.too_large'], 1);
  assert.equal(reasons['rejected.malformed'], undefined);
  const offers = await db.selectFrom('offers').select(sql<string>`count(*)`.as('n')).executeTakeFirstOrThrow();
  assert.equal(reasons['accepted.offer_created'], Number(offers.n));
  assert.ok((reasons['duplicate.delivery'] ?? 0) >= 4 && (reasons['duplicate.purchase'] ?? 0) >= 4);
  assert.ok(reasons['accepted.offer_withdrawn']! >= 1 && reasons['ignored.unlinked']! >= 1);
  assert.ok(health.lastSeenAt && health.lastAcceptedAt && health.lastRejectedAt);
  assert.ok(Date.now() - health.lastSeenAt.getTime() < 60_000);
  assert.equal(health.offerLatencyMs.samples, Number(offers.n));
  assert.ok(health.offerLatencyMs.p50 !== null && health.offerLatencyMs.p95! >= health.offerLatencyMs.p50 && health.offerLatencyMs.p95! < 60_000);
});

test('no stored row carries a Square identifier, amount, receipt or merchant detail', async () => {
  const tables = await sql<{ table_name: string }>`
    select table_name from information_schema.tables where table_schema = ${schema} and table_type = 'BASE TABLE'`.execute(db);
  assert.ok(tables.rows.some(row => row.table_name === 'source_purchases'));
  let dump = '';
  for (const { table_name } of tables.rows) {
    const rows = await sql`select * from ${sql.id(table_name)}`.execute(db);
    dump += JSON.stringify(rows.rows);
  }
  assert.equal(findSentinel(dump), undefined);
  assert.ok(!dump.includes('"amount"') && !dump.includes('"receipt'), 'stored a Square payload field');
  const deliveries = (await db.selectFrom('source_deliveries').selectAll().execute()).length;
  assert.ok(deliveries > 0);
  assert.equal(await purgeSourceDeliveries(db), 0n);
  assert.equal(await purgeSourceDeliveries(db, 0), BigInt(deliveries));
});

test('one eligible checkout reaches the signed-in inbox and an explicit approval credits once', async t => {
  const identity = { issuer: 'https://core.test', subject: randomUUID() };
  const participantId = await resolveParticipant(db, identity);
  const { customerId } = await enrolled(undefined, participantId);
  const app = createConsumerServer({
    db, verifyCore: async token => token === 'local-test-signin'
      ? { ok: true, identity } : { ok: false, reason: 'rejected' },
  });
  app.listen(0, '127.0.0.1');
  await once(app, 'listening');
  t.after(() => new Promise<void>(resolve => app.close(() => resolve())));
  const address = app.address();
  assert.ok(address && typeof address === 'object');
  const origin = 'http://127.0.0.1:' + address.port;
  const checkout = purchase('PAY' + randomUUID(), { customerId });
  assert.equal(outcome(await deliver(checkout)), '200 accepted:offer_created');
  assert.equal(outcome(await deliver(checkout)), '200 duplicate:delivery');
  const signIn = await fetch(origin + '/v1/session', { method: 'POST', headers: { authorization: 'Bearer local-test-signin' } });
  assert.equal(signIn.status, 201);
  const headers = { authorization: 'Bearer ' + (await signIn.json()).token, 'content-type': 'application/json' };
  const inbox = await fetch(origin + '/v1/offers', { headers });
  assert.equal(inbox.status, 200);
  const { offers } = await inbox.json();
  assert.equal(offers.length, 1);
  const [offer] = offers;
  assert.deepEqual([offer.status, offer.terms.fields, offer.rewardCents, offer.simulated], ['pending', ['purchase_category'], 25, true]);
  const credits = async () => (await (await fetch(origin + '/v1/credits', { headers })).json()).balanceCents;
  assert.equal(await credits(), 0);
  for (let i = 0; i < 2; i++) {
    const decision = await fetch(origin + '/v1/offers/' + offer.offerId + '/decision', {
      method: 'POST', headers, body: JSON.stringify({ decision: 'accept', category: 'groceries' }),
    });
    assert.equal(decision.status, 200);
    assert.equal((await decision.json()).status, 'accepted');
  }
  assert.equal(await credits(), 25);
});
