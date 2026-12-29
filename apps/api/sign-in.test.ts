import assert from 'node:assert/strict';
import { createHash, createSign, generateKeyPairSync, randomUUID } from 'node:crypto';
import type { KeyObject } from 'node:crypto';
import { once } from 'node:events';
import { request } from 'node:http';
import type { Server } from 'node:http';
import { after, before, test } from 'node:test';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import { databaseRoles, migrate, openDatabase, sweepExpiredSignInCodes } from '../../packages/db/index.ts';
import type { Database } from '../../packages/db/index.ts';
import { createConsumerServer, parseFields } from './server.ts';
import { issueSquarePass } from '../../packages/sources/pairing.ts';
import { fixtureConfig, signFixture, squareFixture } from '../../packages/sources/fixtures/index.ts';
import { readSquareEvent } from '../../packages/sources/square.ts';
import { recordPurchase } from '../../packages/db/sources.ts';
import { dispatchNextFoundry } from '../../packages/foundry-sync/dispatch.ts';
import type { FoundrySyncEvent } from '../../packages/foundry-sync/contracts.ts';
import { canErase } from './account.ts';
import {
  appleIssuer, emailIssuer, googleIssuer, normalizeEmail, oidcVerifier, signInFromEnv, signInIdentity, SignInConfigError,
} from './sign-in.ts';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database before running database tests.');
const admin = openDatabase(connectionString);
const schemaName = 'consumer_sign_in_test_' + randomUUID().replaceAll('-', '');
const digestKey = 'test-digest-key-at-least-32-characters';
const squareKey = Buffer.from(randomUUID().replaceAll('-', ''));
const bundleId = 'co.molterra.consumer';
const googleClient = 'ios-client.apps.googleusercontent.com';
let db: Kysely<Database>;
let service: Kysely<Database>;
let deletion: Kysely<Database>;
let server: Server;
let bare: Server;
let port = 0;
let barePort = 0;

// Stands in for Apple and Google: one signing key each, published the way their key endpoints publish them.
function provider(kid: string) {
  const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  return { kid, privateKey, jwk: { ...publicKey.export({ format: 'jwk' }), kid, alg: 'RS256', use: 'sig' } };
}
const apple = provider('apple-key-1');
const google = provider('google-key-1');

function idToken(key: { kid: string; privateKey: KeyObject }, claims: Record<string, unknown>, header: Record<string, unknown> = {}): string {
  const now = Math.floor(Date.now() / 1000);
  const encode = (value: unknown) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const signed = encode({ alg: 'RS256', kid: key.kid, ...header }) + '.' + encode({ iat: now, exp: now + 300, ...claims });
  return signed + '.' + createSign('RSA-SHA256').update(signed).sign(key.privateKey).toString('base64url');
}
const appleToken = (claims: Record<string, unknown> = {}) => idToken(apple, { iss: appleIssuer, aud: bundleId, sub: '001234.abc', ...claims });
function appleProof(claims: Record<string, unknown> = {}) {
  const nonce = randomUUID();
  return { identityToken: appleToken({ nonce: createHash('sha256').update(nonce).digest('hex'), ...claims }), nonce };
}
const googleToken = (claims: Record<string, unknown> = {}) => idToken(google, { iss: googleIssuer, aud: googleClient, sub: '1122334455', ...claims });

// Stands in for the email provider: records what would have been sent.
const sent: { email: string; code: string }[] = [];
let emailDown = false;

before(async () => {
  await sql`CREATE SCHEMA ${sql.id(schemaName)}`.execute(admin);
  const connection = new URL(connectionString);
  connection.searchParams.set('options', ('-c search_path=' + schemaName));
  db = openDatabase(connection.toString());
  await migrate(db);
  connection.searchParams.set('options', `-c search_path=${schemaName} -c role=${databaseRoles.app}`);
  service = openDatabase(connection.toString());
  connection.searchParams.set('options', `-c search_path=pg_catalog,${schemaName} -c role=${databaseRoles.deletion}`);
  deletion = openDatabase(connection.toString());
  const verifyCore = async () => ({ ok: false, reason: 'rejected' } as const);
  server = createConsumerServer({
    db: service, deletion, verifyCore, squareKey, signIn: {
      digestKey,
      apple: oidcVerifier({ issuers: [appleIssuer], audiences: [bundleId], fetchKeys: async () => [apple.jwk] }),
      google: oidcVerifier({ issuers: [googleIssuer, 'accounts.google.com'], audiences: [googleClient], fetchKeys: async () => [google.jwk] }),
      sendCode: async (email, code) => { if (emailDown) return false; sent.push({ email, code }); return true; },
    },
  });
  bare = createConsumerServer({ db, verifyCore });
  server.listen(0, '127.0.0.1');
  bare.listen(0, '127.0.0.1');
  await Promise.all([once(server, 'listening'), once(bare, 'listening')]);
  port = (server.address() as { port: number }).port;
  barePort = (bare.address() as { port: number }).port;
});

after(async () => {
  await Promise.all([server, bare].map(each => new Promise<void>(resolve => each.close(() => resolve()))));
  try {
    await Promise.all([db?.destroy(), service?.destroy(), deletion?.destroy()]);
    await sql`DROP SCHEMA IF EXISTS ${sql.id(schemaName)} CASCADE`.execute(admin);
  } finally {
    await admin.destroy();
  }
});

function post(path: string, body: unknown, options: { port?: number; headers?: Record<string, string>; method?: string } = {}) {
  return new Promise<{ status: number; json: any }>((resolve, reject) => {
    const req = request({
      hostname: '127.0.0.1', port: options.port ?? port, method: options.method ?? 'POST', path,
      headers: options.headers ?? { 'Content-Type': 'application/json' },
    }, res => {
      let raw = '';
      res.setEncoding('utf8').on('data', chunk => { raw += chunk; });
      res.on('end', () => resolve({ status: res.statusCode ?? 0, json: raw ? JSON.parse(raw) : undefined }));
    });
    req.on('error', reject).end(typeof body === 'string' ? body : JSON.stringify(body));
  });
}

async function everythingStored(): Promise<string> {
  const tables = ['participants', 'participant_identities', 'consumer_sessions', 'email_sign_in_codes'] as const;
  return JSON.stringify(await Promise.all(tables.map(table => db.selectFrom(table).selectAll().execute())));
}

async function codeFor(email: string): Promise<string> {
  const before = sent.length;
  assert.equal((await post('/v1/session/email/code', { email })).status, 202);
  assert.equal(sent.length, before + 1);
  return sent.at(-1)!.code;
}

test('an Apple or Google sign-in opens a session for one participant per account, and stores no account ID or token', async () => {
  const proof = appleProof();
  const token = proof.identityToken;
  const first = await post('/v1/session/apple', proof);
  assert.equal((await post('/v1/session/apple', proof)).status, 401);
  assert.equal(first.status, 201);
  assert.match(first.json.token, /^mcs_/);
  const days = (Date.parse(first.json.expiresAt) - Date.now()) / 86_400_000;
  assert.ok(days > 29.9 && days <= 30, String(days));
  const second = await post('/v1/session/apple', appleProof());
  assert.equal(second.status, 201);
  const identity = signInIdentity(digestKey, appleIssuer, '001234.abc');
  const linked = await db.selectFrom('participant_identities').selectAll().where('issuer', '=', appleIssuer).execute();
  assert.equal(linked.length, 1);
  assert.equal(linked[0]!.subject, identity.subject);
  assert.equal((await db.selectFrom('consumer_sessions').selectAll().where('participant_id', '=', linked[0]!.participant_id).execute()).length, 2);

  // The same account number at Google is a different person.
  const viaGoogle = await post('/v1/session/google', { idToken: googleToken({ sub: '001234.abc' }) });
  assert.equal(viaGoogle.status, 201);
  const google = await db.selectFrom('participant_identities').selectAll().where('issuer', '=', googleIssuer).execute();
  assert.equal(google.length, 1);
  assert.notEqual(google[0]!.participant_id, linked[0]!.participant_id);
  assert.equal((await post('/v1/session/google', { idToken: googleToken({ sub: '001234.abc', iss: 'accounts.google.com' }) })).status, 201);
  assert.equal((await db.selectFrom('participant_identities').selectAll().where('issuer', '=', googleIssuer).execute()).length, 1);

  // Concurrent first sign-ins link exactly one participant.
  const fresh = Array.from({ length: 4 }, () => post('/v1/session/apple', appleProof({ sub: 'concurrent' })));
  assert.deepEqual((await Promise.all(fresh)).map(response => response.status), [201, 201, 201, 201]);
  const concurrent = signInIdentity(digestKey, appleIssuer, 'concurrent').subject;
  assert.equal((await db.selectFrom('participant_identities').selectAll().where('subject', '=', concurrent).execute()).length, 1);

  const stored = await everythingStored();
  for (const secret of ['001234.abc', token, first.json.token]) assert.ok(!stored.includes(secret));

  // The session is the same kind the rest of the API accepts.
  const inbox = await new Promise<number>((resolve, reject) => {
    request({ hostname: '127.0.0.1', port, path: '/v1/offers', headers: { Authorization: 'Bearer ' + first.json.token } },
      res => { res.resume(); resolve(res.statusCode ?? 0); }).on('error', reject).end();
  });
  assert.equal(inbox, 200);
});

test('Apple challenges are required, bound to the signed token, fresh and single use across concurrent requests', async () => {
  const proof = appleProof({ sub: 'new-phone' });
  assert.equal((await post('/v1/session/apple', { identityToken: proof.identityToken })).status, 400);
  assert.equal((await post('/v1/session/apple', { ...proof, nonce: randomUUID() })).status, 401);
  assert.equal((await post('/v1/session/apple', appleProof({ nonce: undefined }))).status, 401);
  assert.equal((await post('/v1/session/apple', appleProof({ iat: Math.floor(Date.now()/1000) - 700 }))).status, 401);
  const results = await Promise.all([post('/v1/session/apple', proof), post('/v1/session/apple', proof)]);
  assert.deepEqual(results.map(row => row.status).sort(), [201, 401]);
});

test('a token that is forged, expired or meant for another app is rejected and opens no session', async () => {
  const count = async () => Number((await db.selectFrom('consumer_sessions').select(eb => eb.fn.countAll().as('n')).executeTakeFirstOrThrow()).n);
  const before = await count();
  const stranger = provider('apple-key-1');
  const now = Math.floor(Date.now() / 1000);
  const [head, claims] = appleToken().split('.');
  const rejected = [
    idToken(stranger, { iss: appleIssuer, aud: bundleId, sub: 'x' }),
    appleToken({ aud: 'co.someone.else' }),
    appleToken({ iss: googleIssuer }),
    appleToken({ exp: now - 1 }),
    appleToken({ iat: now + 3600 }),
    appleToken({ sub: '' }),
    appleToken({ aud: [bundleId] }),
    idToken({ kid: 'unknown-key', privateKey: apple.privateKey }, { iss: appleIssuer, aud: bundleId, sub: 'x' }),
    idToken(apple, { iss: appleIssuer, aud: bundleId, sub: 'x' }, { alg: 'HS256' }),
    head + '.' + claims + '.',
    'not-a-token',
    googleToken(),
  ];
  for (const token of rejected) {
    const response = await post('/v1/session/apple', { identityToken: token, nonce: randomUUID() });
    assert.deepEqual([response.status, response.json], [401, { error: 'sign_in_rejected' }], token.slice(0, 40));
  }
  assert.equal((await post('/v1/session/google', { idToken: appleToken() })).status, 401);
  assert.equal((await post('/v1/session/google', { idToken: googleToken({ aud: 'web-client.apps.googleusercontent.com' }) })).status, 401);
  assert.equal(await count(), before);

  for (const body of ['', '{}', '[]', '{"identityToken":1}', '{"identityToken":"a","extra":"b"}', '{"idToken":"a"}', 'x'.repeat(9000)]) {
    assert.equal((await post('/v1/session/apple', body)).status, 400, body.slice(0, 40));
  }
  assert.equal((await post('/v1/session/apple', appleProof(), { headers: { 'Content-Type': 'text/plain' } })).status, 415);
  assert.equal((await post('/v1/session/apple', '', { method: 'GET', headers: {} })).status, 405);
  assert.equal((await post('/v1/session/apple', appleProof(),
    { headers: { 'Content-Type': 'application/json', Origin: 'https://example.com' } })).status, 403);
  assert.equal(await count(), before);
});

test('signing keys are refetched for a new key at most once a minute and hourly otherwise, and an outage is not a rejection', async () => {
  let now = 1_000_000_000_000;
  let fetches = 0;
  let published: unknown[] | null = null;
  const verifier = oidcVerifier({
    issuers: [appleIssuer], audiences: [bundleId], now: () => now,
    fetchKeys: async () => { fetches += 1; return published as never; },
  });
  const token = (key = apple) => {
    const seconds = Math.floor(now / 1000);
    return idToken(key, { iss: appleIssuer, aud: bundleId, sub: 'rotation', iat: seconds, exp: seconds + 300 });
  };
  assert.deepEqual(await verifier(token()), { ok: false, reason: 'unavailable' });
  assert.deepEqual(await verifier(token()), { ok: false, reason: 'unavailable' });
  assert.equal(fetches, 1);
  now += 5_001;
  published = [apple.jwk, { kty: 'EC', kid: 'ignored' }, { kty: 'RSA', kid: 'broken' }];
  const simultaneous = await Promise.all(Array.from({ length: 10 }, () => verifier(token())));
  for (const result of simultaneous) assert.deepEqual(result, { ok: true, subject: 'rotation' });
  assert.equal(fetches, 2);
  const rotated = provider('apple-key-2');
  published = [rotated.jwk];
  assert.deepEqual(await verifier(token(rotated)), { ok: false, reason: 'rejected' });
  assert.equal(fetches, 2);
  now += 61_000;
  assert.deepEqual(await verifier(token(rotated)), { ok: true, subject: 'rotation' });
  assert.equal(fetches, 3);
  // The retired key no longer verifies.
  assert.deepEqual(await verifier(token()), { ok: false, reason: 'rejected' });

  // A key the provider withdraws stops verifying within the hour, even with no new key ID to prompt a refetch.
  published = [];
  now += 3_599_000;
  assert.deepEqual(await verifier(token(rotated)), { ok: true, subject: 'rotation' });
  now += 2_000;
  assert.deepEqual(await verifier(token(rotated)), { ok: false, reason: 'rejected' });
  assert.equal(fetches, 4);
  // Keys that are due a refetch are not trusted while the provider cannot be reached.
  published = [rotated.jwk];
  now += 61_000;
  assert.deepEqual(await verifier(token(rotated)), { ok: true, subject: 'rotation' });
  published = null;
  now += 3_600_000;
  assert.deepEqual(await verifier(token(rotated)), { ok: false, reason: 'unavailable' });
});

test('an emailed code signs in once, and the address and code are never stored', async () => {
  const code = await codeFor('  Pat.Lee@Example.com ');
  assert.match(code, /^[0-9]{6}$/);
  assert.equal(sent.at(-1)!.email, 'pat.lee@example.com');
  const stored = await everythingStored();
  assert.ok(!stored.includes('pat.lee') && !stored.includes(JSON.stringify(code)));

  const wrong = code === '000000' ? '000001' : '000000';
  assert.deepEqual((await post('/v1/session/email', { email: 'pat.lee@example.com', code: wrong })).json, { error: 'sign_in_rejected' });
  assert.equal((await post('/v1/session/email', { email: 'someone.else@example.com', code })).status, 401);
  const session = await post('/v1/session/email', { email: 'PAT.LEE@example.com', code });
  assert.equal(session.status, 201);
  assert.match(session.json.token, /^mcs_/);
  assert.equal((await post('/v1/session/email', { email: 'pat.lee@example.com', code })).status, 401);

  // Signing in again reaches the same participant.
  await db.deleteFrom('email_sign_in_codes').execute();
  const again = await codeFor('pat.lee@example.com');
  assert.equal((await post('/v1/session/email', { email: 'pat.lee@example.com', code: again })).status, 201);
  const linked = await db.selectFrom('participant_identities').selectAll().where('issuer', '=', emailIssuer).execute();
  assert.equal(linked.length, 1);
  assert.equal(linked[0]!.subject, signInIdentity(digestKey, emailIssuer, 'pat.lee@example.com').subject);
  assert.ok(!(await everythingStored()).includes('pat.lee'));

  for (const body of [{ email: 'not-an-address' }, { email: 'a@b' }, { email: 'a@b.com, c@d.com' }, { email: 'a@b.com', code: '1' }, {}]) {
    assert.equal((await post('/v1/session/email/code', body)).status, 400, JSON.stringify(body));
  }
  assert.equal((await post('/v1/session/email', { email: 'pat.lee@example.com', code: '12345' })).status, 401);
  assert.equal((await post('/v1/session/email', { email: 'pat.lee@example.com' })).status, 400);
});

test('a code allows five wrong guesses, expires, and a second request within a minute sends nothing', async () => {
  const email = 'guess@example.com';
  const code = await codeFor(email);
  const before = sent.length;
  assert.equal((await post('/v1/session/email/code', { email })).status, 202);
  assert.equal(sent.length, before);
  const wrong = code === '111111' ? '222222' : '111111';
  for (let attempt = 0; attempt < 5; attempt += 1) {
    assert.equal((await post('/v1/session/email', { email, code: wrong })).status, 401);
  }
  assert.equal((await post('/v1/session/email', { email, code })).status, 401);

  // After the wait a new code replaces the spent one.
  await db.updateTable('email_sign_in_codes').set({ sent_at: sql<Date>`clock_timestamp() - interval '61 seconds'` }).execute();
  const next = await codeFor(email);
  await db.updateTable('email_sign_in_codes')
    .set({ sent_at: sql<Date>`clock_timestamp() - interval '11 minutes'`, expires_at: sql<Date>`clock_timestamp() - interval '1 minute'` }).execute();
  assert.equal((await post('/v1/session/email', { email, code: next })).status, 401);
  assert.equal(await sweepExpiredSignInCodes(db), 1n);
  assert.equal((await db.selectFrom('email_sign_in_codes').selectAll().execute()).length, 0);
});

test('a code that could not be delivered is not kept, so the person can ask again at once', async () => {
  emailDown = true;
  const failed = await post('/v1/session/email/code', { email: 'down@example.com' });
  assert.deepEqual([failed.status, failed.json], [503, { error: 'sign_in_unavailable' }]);
  assert.equal((await db.selectFrom('email_sign_in_codes').selectAll().execute()).length, 0);
  emailDown = false;
  const code = await codeFor('down@example.com');
  assert.equal((await post('/v1/session/email', { email: 'down@example.com', code })).status, 201);
});

test('sign-in routes answer 404 for a method that is not configured', async () => {
  for (const path of ['/v1/session/apple', '/v1/session/google', '/v1/session/email/code', '/v1/session/email']) {
    const response = await post(path, {}, { port: barePort });
    assert.deepEqual([response.status, response.json], [404, { error: 'not_found' }], path);
  }
});

test('erasure must be available in the account schema before collecting a profile', async () => {
  assert.equal(await canErase(service, service), false);
  assert.equal(await canErase(service, deletion), true);
  assert.equal(await canErase(service, admin), false);
});

test('native sign-in restores the store and only a reviewed category reaches the Foundry sender', async () => {
  const login = async (sub: string) => {
    const result = await post('/v1/session/apple', appleProof({ sub }));
    assert.equal(result.status, 201);
    const headers = { 'Content-Type': 'application/json', Authorization: 'Bearer ' + result.json.token };
    return (path: string, method = 'GET', body?: unknown) => post('/v1/' + path, body, { method, headers });
  };
  const store = 'sources/square';
  const customerId = randomUUID();
  const alice = await login('store-account');
  const pass = issueSquarePass(fixtureConfig, customerId, squareKey);
  assert.equal((await alice(store, 'POST', { pass })).json.linked, true);
  const before = (await alice('local-history')).json.scope;
  assert.equal((await alice('session', 'DELETE')).status, 204);

  const raw = squareFixture('square-payment-completed', {
    eventId: randomUUID(), customerId, paymentId: randomUUID(), createdAt: new Date(),
  });
  const event = readSquareEvent(fixtureConfig, raw, signFixture(raw), new Date());
  assert.ok(event.kind === 'purchase');
  const result = await recordPurchase(service, { ...event, source: 'square', rewardCents: 25, offerTtlMs: 3600000 });
  assert.ok(result.outcome === 'accepted' && result.reason === 'offer_created');
  const another = await login('other-store-account');
  assert.equal((await another(store)).json.linked, false);
  assert.deepEqual((await another(store)).json.offers, []);
  assert.notEqual((await another('local-history')).json.scope, before);
  const again = await login('store-account');
  assert.equal((await again('local-history')).json.scope, before);
  const inbox = await again(store);
  assert.equal(inbox.json.offers[0].offerId, result.offerId);
  assert.equal((await again('credits')).json.balanceCents, 0);
  const connection = new URL(connectionString!);
  connection.searchParams.set('options', '-c search_path=' + schemaName + ' -c role=' + databaseRoles.foundrySync);
  const worker = openDatabase(connection.toString());
  const sent: FoundrySyncEvent[] = [];
  const dispatch = () => dispatchNextFoundry(worker, async value => { sent.push(value); });
  try {
    assert.equal(await dispatch(), 'idle');
    const path = 'offers/' + result.offerId + '/decision';
    const answer = { decision: 'accept', category: 'dining' };
    assert.equal((await again(path, 'POST', { ...answer, location: 'test' })).status, 400);
    assert.equal(await dispatch(), 'idle');
    for (let i = 0; i < 2; i++) assert.equal((await again(path, 'POST', answer)).status, 200);
    assert.equal((await again('credits')).json.balanceCents, 25);
    assert.equal(await dispatch(), 'sent');
    assert.equal(await dispatch(), 'idle');
    assert.ok(sent[0]?.operation === 'upsert' && sent[0].value === 'dining');
    assert.equal(sent[0].recordId, result.offerId);
    assert.ok([pass, customerId, before].every(text => !JSON.stringify(sent).includes(text)));
    const offer = await db.selectFrom('offers').select('analytics_id').where('id', '=', result.offerId).executeTakeFirstOrThrow();
    assert.equal((await again('account', 'DELETE')).status, 204);
    const queued = await sql<{ analytics_id: string }>`SELECT analytics_id FROM pending_analytics_erasure`.execute(deletion);
    assert.deepEqual(queued.rows, [offer]);
    await assert.rejects(sql`SELECT * FROM pending_analytics_erasure`.execute(service), /permission denied/);
    assert.equal(await dispatch(), 'sent');
    assert.equal(sent[1]?.operation, 'delete');
    assert.equal(sent[1]?.recordId, result.offerId);
    assert.equal((await again(store)).status, 401);
  } finally { await worker.destroy(); }
});

test('account setup is explicit, adult-only, isolated and erased with all sessions', async () => {
  const signIn = async (sub: string) => (await post('/v1/session/apple', appleProof({ sub }))).json.token;
  const token = await signIn('profile');
  const other = await signIn('other');
  const account = (token: string, method = 'GET', body?: unknown) => post('/v1/account', body, {
    method, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
  });
  const setup = {
    terms: 'account-v1', firstName: 'Pat', lastName: 'Col·lell', birthDate: '1990-04-23', state: 'MO', zip: '63130',
    areas: [], rewardProgram: false, preciseLocation: false, analytics: false,
  };
  assert.equal((await account('bad')).status, 401);
  const terms = (await account(token)).json.accountTerms;
  assert.equal(terms.version, setup.terms);
  assert.match(terms.notice, /legal name, birth date/);
  const accepted = { ...setup, acceptAccountStorage: true };
  for (const change of [{ acceptAccountStorage: false }, { acceptAccountStorage: undefined },
    { terms: undefined }, { birthDate: '2020-01-01' }, { birthDate: '1990-02-30' },
    { firstName: '123' }, { lastName: 'X'.repeat(61) }, { areas: ['health'] }, { receipt: 'no' }, { rewardProgram: 1 }, { zip: '1234' }, { participantId: randomUUID() }]) {
    assert.equal((await account(token, 'PUT', { ...accepted, ...change })).status, 400);
  }
  assert.equal((await account(token)).json.account, null);
  assert.equal((await account(token, 'PUT', accepted)).status, 200);
  assert.equal((await account(other)).json.account, null);
  const again = await signIn('profile');
  const { savedAt, ...receipt } = (await account(again)).json.account;
  assert.deepEqual(receipt, setup);
  assert.ok(Date.parse(savedAt));
  assert.equal((await account(token, 'PUT', { ...accepted, savedAt, lastName: 'Doe' })).status, 409);
  assert.equal((await account(token, 'PUT', { ...accepted, savedAt, analytics: true, areas: ['rides'] })).status, 200);
  assert.deepEqual((await account(again)).json.account.areas, ['rides']);
  const latest = (await account(again)).json.account.savedAt;
  assert.equal((await account(again, 'PUT', { ...accepted, savedAt: latest })).status, 200);
  assert.equal((await account(token, 'PUT', { ...accepted, savedAt: latest, analytics: true })).status, 409);
  assert.equal((await account(token, 'PUT', { ...accepted, analytics: true })).status, 409);
  assert.equal((await account(token)).json.account.analytics, false);
  assert.equal((await account(token, 'DELETE')).status, 204);
  assert.equal((await account(again)).status, 401);
  assert.equal((await account(other)).status, 200);
  assert.equal((await account(await signIn('profile'))).json.account, null);
  assert.equal((await sql`SELECT 1 FROM account_setup`.execute(db)).rows.length, 0);
});

test('sign-in settings come from the environment and need a long digest key', () => {
  assert.equal(signInFromEnv({}), undefined);
  assert.throws(() => signInFromEnv({ APPLE_BUNDLE_ID: bundleId, SIGN_IN_DIGEST_KEY: digestKey }), SignInConfigError);
  assert.throws(() => signInFromEnv({ CONSUMER_NATIVE_SIGN_IN: 'pilot', APPLE_BUNDLE_ID: bundleId, SIGN_IN_DIGEST_KEY: 'short' }), SignInConfigError);
  assert.throws(() => signInFromEnv({ RESEND_API_KEY: 'key', SIGN_IN_DIGEST_KEY: digestKey }), SignInConfigError);
  assert.throws(() => signInFromEnv({
    CONSUMER_NATIVE_SIGN_IN: 'pilot', RESEND_API_KEY: 'key', EMAIL_FROM: 'Molterra <codes@example.com>', RESEND_API_BASE: 'http://example.com', SIGN_IN_DIGEST_KEY: digestKey,
  }), SignInConfigError);
  for (const extra of [{ HOST: '0.0.0.0' }, { NODE_ENV: 'production' }]) {
    assert.throws(() => signInFromEnv({ ...extra, CONSUMER_NATIVE_SIGN_IN: 'pilot', APPLE_BUNDLE_ID: bundleId,
      SIGN_IN_DIGEST_KEY: digestKey }), SignInConfigError);
  }
  const onlyApple = signInFromEnv({ CONSUMER_NATIVE_SIGN_IN: 'pilot', APPLE_BUNDLE_ID: bundleId, SIGN_IN_DIGEST_KEY: digestKey });
  assert.ok(onlyApple?.apple && !onlyApple.google && !onlyApple.sendCode);
  const all = signInFromEnv({
    CONSUMER_NATIVE_SIGN_IN: 'pilot', APPLE_BUNDLE_ID: bundleId, GOOGLE_CLIENT_IDS: 'a.apps.googleusercontent.com, b.apps.googleusercontent.com',
    RESEND_API_KEY: 'key', EMAIL_FROM: 'Molterra <codes@example.com>', RESEND_API_BASE: 'http://127.0.0.1:9', SIGN_IN_DIGEST_KEY: digestKey,
  });
  assert.ok(all?.apple && all.google && all.sendCode);
});

test('one shared sender budget covers concurrent code requests across distinct addresses', async () => {
  const prior = sent.length;
  await sql`UPDATE sign_in_mail_budget SET reservations = array_fill(clock_timestamp(), ARRAY[29])`.execute(db);
  const responses = await Promise.all(['a', 'b', 'c'].map(name => post('/v1/session/email/code', { email: name + '@budget.example' })));
  assert.deepEqual(responses.map(result => result.status), [202, 202, 202]);
  assert.equal(sent.length, prior + 1);
  await sql`UPDATE sign_in_mail_budget SET reservations = array_fill(clock_timestamp() - interval '61 seconds', ARRAY[30])`.execute(db);
  await codeFor('fresh@budget.example');
});

test('a direct peer cannot bypass the local budget with forwarded headers or new recipients', async () => {
  let dispatched = 0;
  await sql`UPDATE sign_in_mail_budget SET reservations = '{}'`.execute(db);
  const local = createConsumerServer({
    db: service, verifyCore: async () => ({ ok: false, reason: 'rejected' }),
    signIn: { digestKey, sendCode: async () => { dispatched++; return true; } },
  });
  local.listen(0, '127.0.0.1');
  await once(local, 'listening');
  try {
    for (let i = 0; i < 18; i++) {
      const response = await post('/v1/session/email/code', { email: 'client' + i + '@throttle.example' }, {
        port: (local.address() as { port: number }).port,
        headers: { 'Content-Type': 'application/json', 'X-Forwarded-For': '192.0.2.' + i },
      });
      assert.equal(response.status, 202);
    }
    assert.equal(dispatched, 15);
  } finally {
    await new Promise<void>(resolve => local.close(() => resolve()));
  }
});

test('addresses are lower-cased and only single plausible addresses pass; bodies hold exactly the named strings', () => {
  assert.equal(normalizeEmail(' A@B.Co '), 'a@b.co');
  for (const bad of ['', 'a', 'a@b', '@b.co', 'a@', 'a b@c.co', 'a@b.co,c@d.co', 'a@b..', 'x'.repeat(250) + '@b.co']) {
    assert.equal(normalizeEmail(bad), null, bad);
  }
  assert.deepEqual(parseFields('{"email":"a"}', ['email']), { email: 'a' });
  for (const bad of [null, 'null', '"a"', '{"email":1}', '{"email":"a","b":"c"}', '{']) assert.equal(parseFields(bad, ['email']), null);
  assert.notEqual(signInIdentity(digestKey, appleIssuer, 'a').subject, signInIdentity(digestKey, googleIssuer, 'a').subject);
  assert.notEqual(signInIdentity(digestKey, appleIssuer, 'a').subject, signInIdentity(digestKey + 'x', appleIssuer, 'a').subject);
});
