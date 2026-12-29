import assert from 'node:assert/strict';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { createServer, request } from 'node:http';
import type { Server } from 'node:http';
import { after, before, test } from 'node:test';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import { createOffer, decideOffer, listOffers, migrate, openDatabase, resolveParticipant } from '../../packages/db/index.ts';
import type { Database } from '../../packages/db/index.ts';
import { issueSquarePass, openSquarePass } from '../../packages/sources/pairing.ts';
import { fixtureConfig, signFixture, squareFixture } from '../../packages/sources/fixtures/index.ts';
import { readSquareEvent } from '../../packages/sources/square.ts';
import { recordPurchase, recordRefund } from '../../packages/db/sources.ts';
import { shoppingOffer } from './shopping.ts';
import { dispatchCheckout, message } from '../../packages/db/checkout-alerts.ts';
import { databaseRoles, eraseParticipant } from '../../packages/db/index.ts';
import { coreApiOrigin, coreVerifier } from './core-identity.ts';
import type { CoreVerification } from './core-identity.ts';
import { createConsumerServer, parseDecision } from './server.ts';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database before running database tests.');
const admin = openDatabase(connectionString);
const schemaName = 'consumer_api_test_' + randomUUID().replaceAll('-', '');
const issuer = 'http://127.0.0.1:1';
let db: Kysely<Database>;
let server: Server;
let port = 0;
// Stands in for Core: maps an access token to the Core user it belongs to.
const coreUsers = new Map<string, string>();
const squareKey = randomBytes(32);
let coreDown = false;
const coreCalls: string[] = [];

before(async () => {
  await sql`CREATE SCHEMA ${sql.id(schemaName)}`.execute(admin);
  const connection = new URL(connectionString);
  connection.searchParams.set('options', ('-c search_path=' + schemaName));
  db = openDatabase(connection.toString());
  await migrate(db);
  server = createConsumerServer({
    db, squareKey, pushEnvironment: 'sandbox', verifyCore: async (token): Promise<CoreVerification> => {
      coreCalls.push(token);
      if (coreDown) return { ok: false, reason: 'unavailable' };
      const subject = coreUsers.get(token);
      return subject ? { ok: true, identity: { issuer, subject } } : { ok: false, reason: 'rejected' };
    },
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address === 'object');
  port = address.port;
});

after(async () => {
  await new Promise<void>(resolve => server.close(() => resolve()));
  try {
    if (db) await db.destroy();
    await sql`DROP SCHEMA IF EXISTS ${sql.id(schemaName)} CASCADE`.execute(admin);
  } finally {
    await admin.destroy();
  }
});

function call(method: string, path: string, headers: Record<string, string> = {}, body?: string) {
  return new Promise<{ status: number; json: any; raw: string }>((resolve, reject) => {
    const req = request({ hostname: '127.0.0.1', port, method, path, headers }, res => {
      let raw = '';
      res.setEncoding('utf8').on('data', chunk => { raw += chunk; });
      res.on('end', () => resolve({ status: res.statusCode ?? 0, raw, json: raw ? JSON.parse(raw) : undefined }));
    });
    req.on('error', reject).end(body);
  });
}

async function signIn(coreToken: string): Promise<string> {
  const response = await call('POST', '/v1/session', { Authorization: 'Bearer ' + coreToken });
  assert.equal(response.status, 201);
  assert.match(response.json.token, /^mcs_/);
  assert.ok(Date.parse(response.json.expiresAt) > Date.now());
  return response.json.token;
}

async function offerFor(coreUser: string) {
  const participantId = await resolveParticipant(db, { issuer, subject: coreUser });
  return createOffer(db, { participantId, sourceEventId: randomUUID(), rewardCents: 25, expiresAt: new Date(Date.now() + 3_600_000) });
}

const json = (token: string) => ({ Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' });

test('only the same signed-in participant can restore a device timeline and there is no upload path', async () => {
  const path = '/v1/local-history';
  assert.equal((await call('GET', path)).status, 401);
  const owner = randomUUID();
  coreUsers.set('history-a', owner);
  coreUsers.set('history-b', randomUUID());
  const token = await signIn('history-a');
  const first = await call('GET', path, json(token));
  assert.equal(first.status, 200);
  assert.deepEqual(Object.keys(first.json), ['scope']);
  assert.equal(Buffer.from(first.json.scope, 'base64').length, 32);
  assert.ok(!first.raw.includes(owner));
  assert.equal((await call('GET', path, json(await signIn('history-a')))).raw, first.raw);
  assert.notEqual((await call('GET', path, json(await signIn('history-b')))).raw, first.raw);
  assert.equal((await call('POST', path, json(token), '{}')).status, 405);
  assert.equal((await call('DELETE', '/v1/session', json(token))).status, 204);
  assert.equal((await call('GET', path, json(token))).status, 401);
});

test('a Core sign-in opens a consumer session bound to one participant, and the Core token is not stored', async () => {
  const coreUser = randomUUID();
  coreUsers.set('core-token-a1', coreUser);
  coreUsers.set('core-token-a2', coreUser);
  const first = await signIn('core-token-a1');
  const second = await signIn('core-token-a2');
  assert.notEqual(first, second);
  const identities = await db.selectFrom('participant_identities').selectAll().where('subject', '=', coreUser).execute();
  assert.equal(identities.length, 1);
  const sessions = await db.selectFrom('consumer_sessions').selectAll().where('participant_id', '=', identities[0]!.participant_id).execute();
  assert.equal(sessions.length, 2);
  assert.ok(!JSON.stringify(sessions).includes('core-token') && !JSON.stringify(sessions).includes(first));
  // Concurrent first sign-ins for a new account link exactly one participant.
  const fresh = randomUUID();
  coreUsers.set('core-token-b', fresh);
  await Promise.all(Array.from({ length: 4 }, () => signIn('core-token-b')));
  assert.equal((await db.selectFrom('participant_identities').selectAll().where('subject', '=', fresh).execute()).length, 1);
  // The consumer session is the only credential later routes accept.
  assert.equal((await call('GET', '/v1/offers', { Authorization: 'Bearer core-token-a1' })).status, 401);
});

test('Core rejections and outages are distinguished, and no session is issued', async () => {
  const before = await db.selectFrom('consumer_sessions').select(eb => eb.fn.countAll().as('n')).executeTakeFirstOrThrow();
  assert.deepEqual((await call('POST', '/v1/session')).json, { error: 'core_sign_in_required' });
  assert.equal((await call('POST', '/v1/session', { Authorization: 'Basic abc' })).status, 401);
  assert.deepEqual((await call('POST', '/v1/session', { Authorization: 'Bearer revoked' })).json, { error: 'core_sign_in_required' });
  coreDown = true;
  try {
    const down = await call('POST', '/v1/session', { Authorization: 'Bearer anything' });
    assert.equal(down.status, 503);
    assert.deepEqual(down.json, { error: 'core_unavailable' });
  } finally { coreDown = false; }
  const afterCount = await db.selectFrom('consumer_sessions').select(eb => eb.fn.countAll().as('n')).executeTakeFirstOrThrow();
  assert.equal(Number(afterCount.n), Number(before.n));
});

test('each participant reads only their own inbox, offers and credits', async () => {
  const alice = randomUUID(); const bob = randomUUID();
  coreUsers.set('core-alice', alice); coreUsers.set('core-bob', bob);
  const aliceOffer = await offerFor(alice);
  const bobOffer = await offerFor(bob);
  const aliceToken = await signIn('core-alice');
  const bobToken = await signIn('core-bob');
  const inbox = await call('GET', '/v1/offers', { Authorization: 'Bearer ' + aliceToken });
  assert.equal(inbox.status, 200);
  assert.deepEqual(inbox.json.offers.map((offer: { offerId: string }) => offer.offerId), [aliceOffer.id]);
  assert.deepEqual(Object.keys(inbox.json.offers[0]).sort(), ['currency', 'expiresAt', 'offerId', 'rewardCents', 'simulated', 'status', 'terms']);
  assert.deepEqual(inbox.json.offers[0].terms, {
    version: 'purchase-category-v1', recipient: 'Molterra', purpose: 'First-party purchase category research',
    retentionDays: 30, fields: ['purchase_category'],
  });
  assert.ok(!inbox.raw.includes(aliceOffer.participantId) && !inbox.raw.includes(aliceOffer.analyticsId) && !inbox.raw.includes(alice));
  assert.equal((await call('GET', '/v1/offers/' + aliceOffer.id, { Authorization: 'Bearer ' + aliceToken })).json.status, 'pending');
  // Bob cannot read or decide Alice's offer; both look like a missing offer.
  assert.deepEqual((await call('GET', '/v1/offers/' + aliceOffer.id, { Authorization: 'Bearer ' + bobToken })).json, { error: 'not_found' });
  const stolen = await call('POST', '/v1/offers/' + aliceOffer.id + '/decision', json(bobToken), '{"decision":"accept","category":"dining"}');
  assert.equal(stolen.status, 404);
  assert.deepEqual(await db.selectFrom('offer_decisions').selectAll().where('offer_id', '=', aliceOffer.id).execute(), []);
  assert.equal((await call('GET', '/v1/offers/' + bobOffer.id, { Authorization: 'Bearer ' + bobToken })).status, 200);
  assert.equal((await call('GET', '/v1/offers/' + randomUUID(), { Authorization: 'Bearer ' + bobToken })).status, 404);
});

test('an approval credits the signed-in participant once, a decline stores nothing, and decisions are final', async () => {
  const carol = randomUUID();
  coreUsers.set('core-carol', carol);
  const accepted = await offerFor(carol);
  const declined = await offerFor(carol);
  const token = await signIn('core-carol');
  const approve = '{"decision":"accept","category":"groceries"}';
  const path = '/v1/offers/' + accepted.id + '/decision';
  const results = await Promise.all(Array.from({ length: 4 }, () => call('POST', path, json(token), approve)));
  assert.ok(results.every(result => result.status === 200 && result.json.status === 'accepted'));
  assert.equal((await call('POST', path, json(token), '{"decision":"decline"}')).status, 409);
  assert.equal((await call('POST', path, json(token), '{"decision":"accept","category":"other"}')).status, 409);
  const decline = await call('POST', '/v1/offers/' + declined.id + '/decision', json(token), '{"decision":"decline"}');
  assert.equal(decline.json.status, 'declined');
  assert.deepEqual(await db.selectFrom('contributions').select(['offer_id', 'category']).where('offer_id', 'in', [accepted.id, declined.id]).execute(),
    [{ offer_id: accepted.id, category: 'groceries' }]);
  const transfers = await db.selectFrom('reward_transfers').select(['offer_id', 'credit_participant_id', 'amount_cents'])
    .where('offer_id', 'in', [accepted.id, declined.id]).execute();
  assert.deepEqual(transfers, [{ offer_id: accepted.id, credit_participant_id: accepted.participantId, amount_cents: 25 }]);
  const credits = await call('GET', '/v1/credits', { Authorization: 'Bearer ' + token });
  assert.equal(credits.json.balanceCents, 25);
  assert.equal(credits.json.simulated, true);
  assert.deepEqual(credits.json.credits.map((credit: { offerId: string }) => credit.offerId), [accepted.id]);
  // Decided offers stay in the inbox after the pending ones.
  const pending = await offerFor(carol);
  const inbox = await call('GET', '/v1/offers', { Authorization: 'Bearer ' + token });
  assert.equal(inbox.json.offers[0].offerId, pending.id);
  assert.deepEqual(new Set(inbox.json.offers.slice(1).map((offer: { status: string }) => offer.status)), new Set(['accepted', 'declined']));
});

test('pending offers do not crowd decided offers out of the inbox history', async () => {
  const fay = randomUUID();
  const participantId = await resolveParticipant(db, { issuer, subject: fay });
  const pending = await offerFor(fay);
  const decided = [];
  for (let i = 0; i < 3; i++) {
    const offer = await offerFor(fay);
    await decideOffer(db, { participantId, offerId: offer.id, decision: 'decline' });
    decided.push(offer.id);
  }
  const offers = await listOffers(db, participantId, 3, 1);
  assert.deepEqual(offers.map(offer => offer.id), [pending.id, ...decided.reverse()]);
});

test('decision requests carry exactly the decision and permitted field', async () => {
  const dan = randomUUID();
  coreUsers.set('core-dan', dan);
  const offer = await offerFor(dan);
  const token = await signIn('core-dan');
  const path = '/v1/offers/' + offer.id + '/decision';
  for (const body of ['{"decision":"accept"}', '{"decision":"accept","category":"pharmacy"}', '{"decision":"decline","category":"dining"}',
    '{"decision":"decline","decision":"accept"}', '{"decision":"accept","category":"dining","receipt":"x"}',
    ' '.repeat(300) + '{"decision":"decline"}']) {
    assert.equal((await call('POST', path, json(token), body)).status, 400, body);
  }
  assert.equal((await call('POST', path, { Authorization: 'Bearer ' + token }, '{"decision":"decline"}')).status, 415);
  assert.equal((await call('GET', path, { Authorization: 'Bearer ' + token })).status, 405);
  assert.equal((await call('POST', path, { 'Content-Type': 'application/json' }, '{"decision":"decline"}')).status, 401);
  assert.equal((await call('GET', '/v1/offers', { Authorization: 'Bearer ' + token, Origin: 'https://evil.test' })).status, 403);
  assert.equal((await call('GET', '/v1/offers', { Authorization: 'Bearer ' + token, 'Sec-Fetch-Site': 'cross-site' })).status, 403);
  assert.deepEqual(await db.selectFrom('offer_decisions').selectAll().where('offer_id', '=', offer.id).execute(), []);
  assert.deepEqual(parseDecision(' { "decision" : "accept" , "category" : "transport" } '), { decision: 'accept', category: 'transport' });
});

test('sign-out and expiry end the consumer session', async () => {
  const erin = randomUUID();
  coreUsers.set('core-erin', erin);
  const token = await signIn('core-erin');
  assert.equal((await call('GET', '/v1/offers', { Authorization: 'Bearer ' + token })).status, 200);
  assert.equal((await call('DELETE', '/v1/session', { Authorization: 'Bearer ' + token })).status, 204);
  assert.equal((await call('GET', '/v1/offers', { Authorization: 'Bearer ' + token })).status, 401);
  const expiring = await signIn('core-erin');
  await sql`ALTER TABLE consumer_sessions DROP CONSTRAINT consumer_sessions_check`.execute(db);
  await db.updateTable('consumer_sessions').set({ expires_at: new Date(0) }).execute();
  assert.deepEqual((await call('GET', '/v1/credits', { Authorization: 'Bearer ' + expiring })).json, { error: 'sign_in_required' });
  assert.equal((await call('GET', '/v1/credits', { Authorization: 'Bearer mcs_' + 'A'.repeat(43) })).status, 401);
});

test('the Core verifier asks Core /me and trusts only its user ID', async () => {
  const subject = randomUUID();
  const seen: (string | undefined)[] = [];
  const core = createServer((req, res) => {
    seen.push(req.headers.authorization);
    const status = req.url !== '/me' ? 404 : req.headers.authorization === 'Bearer good' ? 200
      : req.headers.authorization === 'Bearer member-removed' ? 403 : req.headers.authorization === 'Bearer odd' ? 200
      : req.headers.authorization === 'Bearer moved' ? 302 : req.headers.authorization === 'Bearer broken' ? 500 : 401;
    res.writeHead(status, { 'Content-Type': 'application/json', ...(status === 302 ? { Location: 'http://127.0.0.1:1/me' } : {}) });
    res.end(status !== 200 ? '' : JSON.stringify(req.headers.authorization === 'Bearer odd'
      ? { user: { id: 'not-a-uuid' } }
      : { user: { id: subject.toUpperCase(), email: 'private@example.test' }, organization: { id: randomUUID() }, role: 'member' }));
  });
  core.listen(0, '127.0.0.1');
  await once(core, 'listening');
  const address = core.address();
  assert.ok(address && typeof address === 'object');
  const origin = coreApiOrigin('http://127.0.0.1:' + address.port);
  const verify = coreVerifier(origin);
  try {
    assert.deepEqual(await verify('good'), { ok: true, identity: { issuer: origin, subject } });
    assert.deepEqual(await verify('expired'), { ok: false, reason: 'rejected' });
    assert.deepEqual(await verify('member-removed'), { ok: false, reason: 'rejected' });
    assert.deepEqual(await verify('odd'), { ok: false, reason: 'unavailable' });
    assert.deepEqual(await verify('moved'), { ok: false, reason: 'unavailable' });
    assert.deepEqual(await verify('broken'), { ok: false, reason: 'unavailable' });
    assert.equal(seen[0], 'Bearer good');
  } finally {
    await new Promise<void>(resolve => core.close(() => resolve()));
  }
  assert.deepEqual(await verify('good'), { ok: false, reason: 'unavailable' });
  assert.equal(coreApiOrigin(undefined), 'https://api.molterra.co');
  for (const value of ['http://api.molterra.co', 'https://api.molterra.co/v1', 'https://user:pw@api.molterra.co', 'https://api.molterra.co/?x=1', 'ftp://x']) {
    assert.throws(() => coreApiOrigin(value), value);
  }
});

test('shopping review is bodyless, session scoped and requires the Foundry writer', async () => {
  const path = '/v1/shopping-offer';
  coreUsers.set('shopping-api', randomUUID());
  const token = await signIn('shopping-api');
  assert.equal((await call('POST', path)).status, 401);
  assert.equal((await call('GET', path, json(token))).status, 405);
  assert.equal((await call('POST', path, json(token), '{"message":"private"}')).status, 400);
  assert.equal((await call('POST', path, json(token), '{"category":"dining"}')).status, 400);
  const quote = await call('POST', path, json(token));
  if (!('foundrySync' in databaseRoles)) {
    assert.deepEqual(quote.json, { error: 'study_unavailable' });
    assert.equal(quote.status, 503);
    assert.deepEqual((await call('GET', '/v1/offers', json(token))).json.offers, []);
    return;
  }
  assert.equal(quote.status, 200);
  assert.equal(quote.json.status, 'pending');
  assert.deepEqual(quote.json.terms.fields, ['purchase_category']);
  const id = quote.json.offerId;
  const approve = () => call('POST', '/v1/offers/' + id + '/decision', json(token), '{"decision":"accept","category":"groceries"}');
  const operations = async () => (await sql<{ operation: string }>`
    SELECT operation FROM foundry_outbox WHERE record_id = ${id} ORDER BY seq`.execute(db)).rows.map(row => row.operation);
  assert.deepEqual(await operations(), []);
  for (const result of await Promise.all([approve(), approve()])) assert.equal(result.status, 200);
  assert.deepEqual(await operations(), ['upsert']);
  await eraseParticipant(db, await resolveParticipant(db, { issuer, subject: coreUsers.get('shopping-api')! }));
  assert.deepEqual(await operations(), ['upsert', 'delete']);
});

test('a shopping quote survives retries across devices, keeps accounts separate and bounds simulated rewards', async () => {
  const subject = randomUUID();
  coreUsers.set('shopping-a', subject);
  coreUsers.set('shopping-b', randomUUID());
  const alice = await signIn('shopping-a'), bob = await signIn('shopping-b');
  const participantId = await resolveParticipant(db, { issuer, subject });
  // Pin one future study day so a UTC midnight during the suite cannot split the window.
  const studyDay = new Date('2099-01-01T12:00:00Z');
  const quote = () => shoppingOffer(db, participantId, studyDay);
  const first = await quote();
  const concurrent = await Promise.all(Array.from({ length: 6 }, quote));
  assert.ok(concurrent.every(o => o.id === first.id && o.status === 'pending'));
  assert.equal(first.expiresAt.toISOString(), '2099-01-02T00:00:00.000Z');
  assert.equal((await call('GET', '/v1/credits', json(alice))).json.balanceCents, 0);
  const body = '{"decision":"accept","category":"transport"}';
  const path = '/v1/offers/' + first.id + '/decision';
  assert.equal((await call('POST', path, json(bob), body)).status, 404);
  assert.equal((await call('POST', path, json(alice), body)).json.status, 'accepted');
  assert.equal((await call('POST', path, json(alice), body)).json.status, 'accepted');
  assert.equal((await call('GET', '/v1/credits', json(alice))).json.balanceCents, 25);
  for (let i = 1; i < 6; i++) {
    const next = await quote();
    assert.notEqual(next.id, first.id);
    await decideOffer(db, { participantId, offerId: next.id, decision: 'decline' });
  }
  await assert.rejects(quote(), { code: 'expired' });
  const nextDay = await shoppingOffer(db, participantId, first.expiresAt);
  assert.equal(nextDay.status, 'pending');
  assert.equal(nextDay.expiresAt.toISOString(), '2099-01-03T00:00:00.000Z');
  assert.equal((await call('GET', '/v1/credits', json(alice))).json.balanceCents, 25);
});

test('a verified pass pairs one signed-in shopper, syncs only their checkout and cannot be replayed', async () => {
  const subject = randomUUID(), customerId = randomUUID();
  coreUsers.set('pass-a', subject);
  coreUsers.set('pass-b', randomUUID());
  const a = json(await signIn('pass-a')), b = json(await signIn('pass-b'));
  const path = '/v1/sources/square';
  const alerts = path + '/alerts';
  const device = randomBytes(32).toString('hex');
  const registration = JSON.stringify({consent: 'checkout-alerts-v1', environment: 'sandbox', device});
  assert.equal((await call('PUT', alerts, json('unknown'), registration)).status, 401);
  assert.equal((await call('PUT', alerts, b, registration)).status, 404);
  assert.equal((await call('PUT', alerts, a, JSON.stringify({device}))).status, 400);
  assert.equal((await call('PUT', alerts, a, registration.replace('sandbox', 'production'))).status, 503);
  const pass = issueSquarePass(fixtureConfig, customerId, squareKey);
  const connect = (headers: typeof a, value = pass) => call('POST', path, headers, JSON.stringify({ pass: value }));
  assert.equal(openSquarePass(pass, randomBytes(32)), null);
  assert.equal(openSquarePass(pass, squareKey, Date.now() + 300_000), null);
  assert.equal((await connect(json('unknown'))).status, 401);
  assert.equal((await connect(a, customerId)).status, 400);
  assert.equal((await connect(a, pass.slice(0, 10) + (pass[10] === 'x' ? 'y' : 'x') + pass.slice(11))).status, 400);
  assert.equal((await call('POST', path, a, JSON.stringify({ pass, customerId }))).status, 400);
  assert.equal((await connect(a, issueSquarePass(fixtureConfig, customerId, squareKey, Date.now() - 400_000))).status, 400);
  assert.deepEqual((await call('GET', path, a)).json, { available: true, linked: false, pushAvailable: true, offers: [] });
  const secondPass = issueSquarePass(fixtureConfig, customerId, squareKey);
  const attempts = await Promise.all([connect(a), connect(a)]);
  assert.deepEqual(attempts.map(r => r.status).sort(), [200,409]);
  assert.equal((await connect(b)).status, 409);
  assert.equal((await connect(b, issueSquarePass(fixtureConfig, customerId, squareKey))).status, 409);
  assert.equal((await connect(a, issueSquarePass(fixtureConfig, randomUUID(), squareKey))).status, 409);
  const checkout = async (createdAt = new Date()) => {
    const raw = squareFixture('square-payment-completed', { eventId: randomUUID(), customerId, paymentId: randomUUID(), createdAt });
    const signal = readSquareEvent(fixtureConfig, raw, signFixture(raw), new Date());
    assert.ok(signal.kind === 'purchase');
    return recordPurchase(db, { ...signal, source: 'square', rewardCents: 25, offerTtlMs: 3600000 });
  };
  assert.equal((await checkout(new Date(Date.now() - 10000))).reason, 'unlinked');
  assert.equal((await call('PUT', alerts, {...a, 'Content-Type': 'application/json; charset=utf-8'}, registration)).status, 204);
  assert.equal((await call('PUT', alerts, a, registration)).status, 204);
  assert.equal(await dispatchCheckout(db, async () => 'accepted'), 'idle');
  const receipt = await checkout();
  assert.ok(receipt.reason === 'offer_created' && receipt.outcome === 'accepted');
  assert.equal(await dispatchCheckout(db, async () => { throw new Error('timeout'); }), 'retry');
  assert.equal(await dispatchCheckout(db, async () => 'accepted'), 'idle');
  await sql`UPDATE checkout_alerts SET next_at = now() WHERE device = ${device}`.execute(db);
  const sent: unknown[] = [];
  const deliveries = await Promise.all([1,2].map(() => dispatchCheckout(db, async alert => {
    sent.push(message(alert));
    return 'accepted';
  })));
  assert.deepEqual(deliveries.sort(), ['accepted','idle']);
  assert.deepEqual(sent, [{ aps: {alert: {title: 'New checkout offer', body: 'Share one purchase category for $0.25 in simulated credit.'},
    sound: 'default'}, checkoutOffer: receipt.offerId }]);
  await offerFor(subject);
  const synced = await call('GET', path, json(await signIn('pass-a')));
  assert.equal(synced.json.linked, true);
  assert.deepEqual(synced.json.offers.map((o: any) => o.offerId), [receipt.offerId]);
  assert.ok(!synced.raw.includes(pass) && !synced.raw.includes(customerId) && !synced.raw.includes(subject));
  assert.deepEqual((await call('GET', path, b)).json, { available: true, linked: false, pushAvailable: true, offers: [] });
  assert.equal((await call('GET','/v1/credits',a)).json.balanceCents, 0);
  assert.equal((await call('DELETE', path, b)).json.linked, false);
  assert.equal((await call('GET', path, a)).json.linked, true);
  assert.equal((await call('DELETE', path, a)).json.linked, false);
  assert.deepEqual((await sql`SELECT link_id FROM checkout_alerts WHERE device = ${device}`.execute(db)).rows, []);
  assert.equal((await checkout()).reason, 'unlinked');
  assert.notEqual((await connect(a)).status, 200);
  assert.equal((await connect(b, secondPass)).status, 410);
  assert.equal((await connect(b)).status, 409);
  assert.equal((await call('POST', '/v1/offers/'+receipt.offerId+'/decision',a,'{"decision":"decline"}')).status,200);
  assert.deepEqual((await call('GET',path,a)).json.offers, []);
});

test('checkout alerts stop after withdrawal, a decision, invalidation, opt-out or erasure', async () => {
  const owner = randomUUID();
  coreUsers.set('alert-owner', owner);
  const auth = json(await signIn('alert-owner'));
  const path = '/v1/sources/square';
  const alerts = path + '/alerts';
  const customer = randomUUID();
  const pass = issueSquarePass(fixtureConfig, customer, squareKey);
  assert.equal((await call('POST', path, auth, JSON.stringify({pass}))).status, 200);
  const participant = await resolveParticipant(db, { issuer, subject: owner });
  const device = randomBytes(32).toString('hex');
  const register = async () => {
    assert.equal((await call('PUT', alerts, auth, JSON.stringify({ consent: 'checkout-alerts-v1', environment: 'sandbox', device }))).status, 204);
    assert.equal((await call('GET', path, auth)).json.alerts, true);
  };
  const checkout = async () => {
    const raw = squareFixture('square-payment-completed', { eventId: randomUUID(), customerId: customer, paymentId: randomUUID(), createdAt: new Date() });
    const signal = readSquareEvent(fixtureConfig, raw, signFixture(raw), new Date());
    assert.ok(signal.kind === 'purchase');
    const receipt = await recordPurchase(db, { ...signal, source: 'square', rewardCents: 25, offerTtlMs: 3600000 });
    assert.ok(receipt.outcome === 'accepted' && receipt.reason === 'offer_created');
    return { signal, id: receipt.offerId };
  };
  const idle = async () => assert.equal(await dispatchCheckout(db, async () => 'accepted'), 'idle');
  await register();
  const fingerprint = createHash('sha256').update(device).digest('hex');
  const checkPhone = (id: string) => call('GET', path, { ...auth, 'X-Checkout-Device': id });
  assert.equal((await checkPhone('bad')).status, 400);
  const here = await checkPhone(fingerprint);
  assert.equal(here.json.pushAvailable, true);
  assert.equal(here.json.thisPhone, true);
  assert.ok(!here.raw.includes(fingerprint) && !here.raw.includes(device));
  assert.equal((await checkPhone('0'.repeat(64))).json.thisPhone, false);
  assert.equal((await call('DELETE', alerts, {...auth, 'X-Checkout-Device': 'bad'})).status, 400);
  assert.equal((await call('DELETE', alerts, {...auth, 'X-Checkout-Device': '0'.repeat(64)})).status, 204);
  assert.equal((await call('GET', path, auth)).json.alerts, true);
  assert.equal((await call('DELETE', alerts, {...auth, 'X-Checkout-Device': fingerprint})).status, 204);
  assert.equal((await call('GET', path, auth)).json.alerts, false);
  await register();
  const first = await checkout();
  await decideOffer(db, { participantId: participant, offerId: first.id, decision: 'decline' });
  await idle();
  const second = await checkout();
  await recordRefund(db, {source: 'square', deliveryRef: randomUUID(), purchaseRef: second.signal.purchaseRef});
  await idle();
  await checkout();
  assert.equal(await dispatchCheckout(db, async () => 'invalid'), 'invalid');
  assert.equal((await call('GET', path, auth)).json.alerts, false);
  await register();
  await checkout();
  assert.equal((await call('DELETE', alerts, auth)).status, 204);
  await idle();
  await register();
  await checkout();
  await eraseParticipant(db, participant);
  await idle();
  assert.deepEqual((await sql`SELECT link_id FROM checkout_alerts WHERE device = ${device}`.execute(db)).rows, []);
});
