import { createServer, request } from 'node:http';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { readFileSync } from 'node:fs';
import { randomBytes, randomUUID } from 'node:crypto';
import { eraseParticipant, migrate, openDatabase, resolveParticipant } from '../../packages/db/index.ts';
import type { VerifiedIdentity } from '../../packages/db/index.ts';
import { linkSource, sourceHealth, unlinkSource } from '../../packages/db/sources.ts';
import { pilotRewardCents } from '../../packages/contracts/demo.ts';
import { signSquareBody, squareSignatureHeader, squareSubjectRef } from '../../packages/sources/square.ts';
import type { SquareConfig } from '../../packages/sources/square.ts';
import { createConsumerServer } from '../api/server.ts';
import type { CoreVerifier } from '../api/core-identity.ts';
import { createSourceServer, squareWebhookPath } from '../api/sources.ts';

/**
 * Local click-through demo. Runs the real consumer API and Square intake against the
 * consumer database, with a stand-in for Core sign-in and a simulated pilot merchant.
 * Demo-only signing material; never point this at a shared or production database.
 */
const databaseUrl = process.env.DATABASE_URL;
if (!databaseUrl) throw new Error('Set DATABASE_URL to a disposable local database.');
const demoPort = Number(process.env.DEMO_PORT ?? 4500);
const apiPort = Number(process.env.DEMO_API_PORT ?? 4319);
const intakePort = Number(process.env.DEMO_INTAKE_PORT ?? 4320);
const coreIssuer = 'https://core.demo.molterra.test';

const square: SquareConfig = {
  signatureKey: 'demo-signature-key-not-a-secret',
  notificationUrl: 'https://intake.demo.molterra.test' + squareWebhookPath,
  merchantId: 'MLDEMOMERCHANT',
  referenceKey: 'demo-reference-key-not-a-secret-0123456789',
  lateAfterMs: 24 * 3_600_000,
};

interface Persona { id: string; name: string; coreUserId: string; customerId: string; participantId?: string }
interface Purchase { paymentId: string; personaId: string | null; at: string; lastEvent?: { body: Buffer; signature: string } }
interface LogEntry { at: string; text: string; outcome: string }

const personas: Persona[] = [
  { id: 'alex', name: 'Alex', coreUserId: 'a1e70000-0000-4000-8000-00000000a1e7', customerId: 'CUSTDEMOALEX' },
  { id: 'sam', name: 'Sam', coreUserId: '5a300000-0000-4000-8000-0000000005a3', customerId: 'CUSTDEMOSAM' },
];
const purchases: Purchase[] = [];
const log: LogEntry[] = [];

const db = openDatabase(databaseUrl);
await migrate(db);

const identityOf = (p: Persona): VerifiedIdentity => ({ issuer: coreIssuer, subject: p.coreUserId });
const verifyCore: CoreVerifier = async token => {
  const persona = personas.find(p => token === 'demo-core:' + p.coreUserId);
  return persona ? { ok: true, identity: identityOf(persona) } : { ok: false, reason: 'rejected' };
};

const api = createConsumerServer({ db, verifyCore });
const intake = createSourceServer(db, { square, rewardCents: pilotRewardCents, offerTtlMs: 24 * 3_600_000 });
await new Promise<void>(resolve => api.listen(apiPort, '127.0.0.1', resolve));
await new Promise<void>(resolve => intake.listen(intakePort, '127.0.0.1', resolve));

function call(port: number, method: string, path: string, headers: Record<string, string>, body?: Buffer | string) {
  return new Promise<{ status: number; body: string }>((resolve, reject) => {
    const req = request({ host: '127.0.0.1', port, method, path, headers: body ? { ...headers, 'content-length': String(Buffer.byteLength(body)) } : headers }, res => {
      const chunks: Buffer[] = [];
      res.on('data', chunk => chunks.push(chunk));
      res.on('end', () => resolve({ status: res.statusCode ?? 0, body: Buffer.concat(chunks).toString('utf8') }));
    });
    req.on('error', reject);
    req.end(body);
  });
}

function addLog(text: string, outcome: string) {
  log.unshift({ at: new Date().toISOString(), text, outcome });
  log.length = Math.min(log.length, 50);
}

async function participantOf(p: Persona): Promise<string> {
  p.participantId = await resolveParticipant(db, identityOf(p));
  return p.participantId;
}

async function deliver(event: object, label: string, purchase: Purchase, reuse = false) {
  let body: Buffer, signature: string;
  if (reuse && purchase.lastEvent) ({ body, signature } = purchase.lastEvent);
  else {
    body = Buffer.from(JSON.stringify(event));
    signature = signSquareBody(square.signatureKey, square.notificationUrl, body);
    purchase.lastEvent = { body, signature };
  }
  const res = await call(intakePort, 'POST', squareWebhookPath, { 'content-type': 'application/json', [squareSignatureHeader]: signature }, body);
  let outcome = 'HTTP ' + res.status;
  try { const r = JSON.parse(res.body); outcome = r.outcome ? r.outcome + '.' + r.reason : r.error ?? outcome; } catch { /* keep status */ }
  addLog(label, outcome);
  return { status: res.status, outcome };
}

const squareId = () => randomBytes(9).toString('base64url').replace(/[^A-Za-z0-9]/g, 'x').toUpperCase();

function paymentEvent(purchase: Purchase, customerId: string | null) {
  const now = new Date().toISOString();
  return {
    merchant_id: square.merchantId, type: 'payment.updated', event_id: randomUUID(), created_at: now,
    data: { type: 'payment', id: purchase.paymentId, object: { payment: {
      id: purchase.paymentId, created_at: now, updated_at: now, status: 'COMPLETED', source_type: 'CARD',
      amount_money: { amount: 1899, currency: 'USD' }, receipt_number: purchase.paymentId.slice(0, 4),
      ...(customerId ? { customer_id: customerId } : {}),
    } } },
  };
}

function refundEvent(purchase: Purchase) {
  const now = new Date().toISOString();
  return {
    merchant_id: square.merchantId, type: 'refund.updated', event_id: randomUUID(), created_at: now,
    data: { type: 'refund', id: 'REF' + squareId(), object: { refund: {
      id: 'REF' + squareId(), payment_id: purchase.paymentId, status: 'COMPLETED', amount_money: { amount: 1899, currency: 'USD' },
    } } },
  };
}

async function state() {
  const rows = await Promise.all(personas.map(async p => {
    let linked = false, erased = false;
    if (p.participantId) {
      linked = !!await db.selectFrom('source_links').select('id').where('participant_id', '=', p.participantId)
        .where('source', '=', 'square').where('unlinked_at', 'is', null).executeTakeFirst();
      erased = !!await db.selectFrom('participant_erasures').select('participant_id').where('participant_id', '=', p.participantId).executeTakeFirst();
    }
    return { id: p.id, name: p.name, coreToken: 'demo-core:' + p.coreUserId, customerId: p.customerId, linked, erased };
  }));
  return { personas: rows, purchases: purchases.map(({ lastEvent: _e, ...rest }) => rest), log, health: await sourceHealth(db, 'square') };
}

async function readJson(req: IncomingMessage): Promise<Record<string, string>> {
  const chunks: Buffer[] = [];
  for await (const chunk of req) chunks.push(chunk as Buffer);
  try { return JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}'); } catch { return {}; }
}

function send(res: ServerResponse, status: number, body: unknown, type = 'application/json; charset=utf-8') {
  res.writeHead(status, { 'content-type': type, 'cache-control': 'no-store' });
  res.end(typeof body === 'string' ? body : JSON.stringify(body));
}

const page = () => readFileSync(new URL('./index.html', import.meta.url), 'utf8');

const actions: Record<string, (b: Record<string, string>) => Promise<unknown>> = {
  async persona(b) {
    const n = personas.length + 1;
    const p: Persona = { id: 'p' + n + randomBytes(2).toString('hex'), name: (b.name || 'Participant ' + n).slice(0, 24), coreUserId: randomUUID(), customerId: 'CUSTDEMO' + squareId() };
    personas.push(p);
    return { id: p.id };
  },
  async link(b) {
    const p = personas.find(x => x.id === b.personaId)!;
    await linkSource(db, { participantId: await participantOf(p), source: 'square', subjectRef: squareSubjectRef(square, p.customerId) });
    addLog(p.name + ' linked their loyalty account at the pilot merchant', 'linked');
  },
  async unlink(b) {
    const p = personas.find(x => x.id === b.personaId)!;
    await unlinkSource(db, await participantOf(p), 'square');
    addLog(p.name + ' disconnected the merchant link', 'unlinked');
  },
  async purchase(b) {
    const p = b.personaId ? personas.find(x => x.id === b.personaId)! : null;
    const purchase: Purchase = { paymentId: 'PAYDEMO' + squareId(), personaId: p?.id ?? null, at: new Date().toISOString() };
    purchases.unshift(purchase);
    const who = p && b.withLoyalty !== 'false' ? p : null;
    return deliver(paymentEvent(purchase, who?.customerId ?? null),
      'payment.updated COMPLETED: ' + (who ? who.name + ' paid with loyalty account attached' : 'checkout without a loyalty account'), purchase);
  },
  async replay(b) {
    const purchase = purchases.find(x => x.paymentId === b.paymentId)!;
    return deliver({}, 'Square retried the last delivery for ' + purchase.paymentId, purchase, true);
  },
  async update(b) {
    const purchase = purchases.find(x => x.paymentId === b.paymentId)!;
    const p = personas.find(x => x.id === purchase.personaId);
    return deliver(paymentEvent(purchase, p?.customerId ?? null), 'payment.updated again for ' + purchase.paymentId, purchase);
  },
  async refund(b) {
    const purchase = purchases.find(x => x.paymentId === b.paymentId)!;
    return deliver(refundEvent(purchase), 'refund.updated COMPLETED for ' + purchase.paymentId, purchase);
  },
  async badsig() {
    const body = JSON.stringify({ merchant_id: square.merchantId, type: 'payment.updated', event_id: randomUUID(), created_at: new Date().toISOString(), data: { object: {} } });
    const res = await call(intakePort, 'POST', squareWebhookPath, { 'content-type': 'application/json', [squareSignatureHeader]: 'A'.repeat(43) + '=' }, body);
    addLog('Forged webhook with a wrong signature', 'HTTP ' + res.status + ' ' + res.body);
  },
  async erase(b) {
    const p = personas.find(x => x.id === b.personaId)!;
    const result = await eraseParticipant(db, await participantOf(p));
    addLog(p.name + ' erased their account: ' + result.contributionsDeleted + ' categories, ' + result.offersDeleted + ' unpaid offers deleted; ' + result.ledgerOffersRetained + ' paid ledger entries kept', 'erased');
    return result;
  },
  async signin(b) {
    const p = personas.find(x => x.id === b.personaId)!;
    const res = await call(apiPort, 'POST', '/v1/session', { authorization: 'Bearer demo-core:' + p.coreUserId });
    if (res.status === 201) await participantOf(p);
    return { status: res.status, ...JSON.parse(res.body || '{}') };
  },
};

createServer(async (req, res) => {
  try {
    const url = new URL(req.url ?? '/', 'http://demo');
    if (req.method === 'GET' && url.pathname === '/') return send(res, 200, page(), 'text/html; charset=utf-8');
    if (req.method === 'GET' && url.pathname === '/demo/state') return send(res, 200, await state());
    if (req.method === 'POST' && url.pathname.startsWith('/demo/')) {
      const action = actions[url.pathname.slice(6)];
      if (!action) return send(res, 404, { error: 'not_found' });
      const body = await readJson(req);
      try { return send(res, 200, (await action(body)) ?? { ok: true }); }
      catch (error) { return send(res, 409, { error: error instanceof Error ? error.message : 'failed' }); }
    }
    if (url.pathname.startsWith('/api/v1/')) {
      // The consumer API refuses browser requests, so the demo forwards only what a native client would send.
      const chunks: Buffer[] = [];
      for await (const chunk of req) chunks.push(chunk as Buffer);
      const headers: Record<string, string> = {};
      if (req.headers.authorization) headers.authorization = req.headers.authorization;
      if (req.headers['content-type']) headers['content-type'] = req.headers['content-type'];
      const upstream = await call(apiPort, req.method ?? 'GET', url.pathname.slice(4), headers, chunks.length ? Buffer.concat(chunks) : undefined);
      return send(res, upstream.status, upstream.body);
    }
    send(res, 404, { error: 'not_found' });
  } catch {
    send(res, 500, { error: 'demo_failed' });
  }
}).listen(demoPort, process.env.DEMO_HOST ?? '127.0.0.1', () => {
  console.log('Molterra demo on http://127.0.0.1:' + demoPort + ' (consumer API :' + apiPort + ', Square intake :' + intakePort + ')');
});
