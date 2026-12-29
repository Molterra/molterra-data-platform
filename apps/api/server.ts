import { createServer } from 'node:http';
import { createHash } from 'node:crypto';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { pathToFileURL } from 'node:url';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import {
  authenticateSession, closeSession, creditSummary, decideOffer, getOffer, listOffers, openDatabase,
  openSession, resolveParticipant, StoreError,
} from '../../packages/db/index.ts';
import type { Database, Offer, PurchaseCategory } from '../../packages/db/index.ts';
import { coreApiOrigin, coreVerifier } from './core-identity.ts';
import { linkSource, unlinkSource } from '../../packages/db/sources.ts';
import { openSquarePass, pairingKey } from '../../packages/sources/pairing.ts';
import { shoppingAvailable, shoppingOffer } from './shopping.ts';
import { setCheckoutDevice } from '../../packages/db/checkout-alerts.ts';
import type { CoreVerifier } from './core-identity.ts';

const maxBodyBytes = 256;
const maxTokenLength = 4096;
const offerPath = /^\/v1\/offers\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(\/decision)?$/i;
type DecisionBody = { decision: 'accept'; category: PurchaseCategory } | { decision: 'decline' };

export interface ConsumerApi {
  db: Kysely<Database>;
  verifyCore: CoreVerifier;
  squareKey?: Buffer;
  pushEnvironment?: string;
}

function publicOffer(offer: Offer) {
  return {
    offerId: offer.id, status: offer.status, rewardCents: offer.rewardCents, currency: offer.currency,
    simulated: true, expiresAt: offer.expiresAt.toISOString(), terms: {
      version: offer.terms.version, recipient: offer.terms.recipient, purpose: offer.terms.purpose,
      retentionDays: offer.terms.retentionDays, fields: offer.terms.fields,
    },
  };
}

function reply(res: ServerResponse, status: number, body?: unknown, headers: Record<string, string> = {}): void {
  res.writeHead(status, {
    ...(body === undefined ? {} : { 'Content-Type': 'application/json; charset=utf-8' }),
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    ...headers,
  });
  res.end(body === undefined ? undefined : JSON.stringify(body));
}

function bearer(req: IncomingMessage): string | null {
  const value = req.headers.authorization;
  if (!value || value.length > maxTokenLength) return null;
  const match = /^Bearer ([\x21-\x7e]+)$/.exec(value);
  return match?.[1] ?? null;
}

async function readBody(req: IncomingMessage): Promise<string | null> {
  const chunks: Buffer[] = [];
  let length = 0;
  for await (const chunk of req.iterator({ destroyOnReturn: false })) {
    length += Buffer.byteLength(chunk);
    if (length > maxBodyBytes) {
      req.resume();
      return null;
    }
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString('utf8');
}

// Exactly one decision and, for an approval, the one permitted field from the
// closed category list. Matching the literal shape also rejects duplicate keys,
// which JSON.parse would otherwise collapse.
export function parseDecision(raw: string | null): DecisionBody | null {
  if (raw === null) return null;
  const ws = '[\\x20\\t\\r\\n]*';
  const accept = new RegExp(`^${ws}\\{${ws}"decision"${ws}:${ws}"accept"${ws},${ws}"category"${ws}:${ws}"(groceries|transport|dining|other)"${ws}\\}${ws}$`).exec(raw);
  if (accept?.[1]) return { decision: 'accept', category: accept[1] as PurchaseCategory };
  if (new RegExp(`^${ws}\\{${ws}"decision"${ws}:${ws}"decline"${ws}\\}${ws}$`).test(raw)) return { decision: 'decline' };
  return null;
}

export function createConsumerServer({ db, verifyCore, squareKey, pushEnvironment }: ConsumerApi) {
  return createServer({ maxHeaderSize: 8192, requestTimeout: 10_000, headersTimeout: 10_000 }, async (req, res) => {
    // Native clients only. Browsers attach these headers; no web origin may call this API.
    if (req.headers.origin !== undefined || req.headers['sec-fetch-site'] !== undefined) {
      reply(res, 403, { error: 'native_client_required' });
      return;
    }
    try {
      const path = req.url ?? '';
      const token = bearer(req);
      if (path === '/v1/session') {
        if (req.method === 'POST') {
          if (!token) { reply(res, 401, { error: 'core_sign_in_required' }); return; }
          const verified = await verifyCore(token);
          if (!verified.ok) {
            reply(res, verified.reason === 'rejected' ? 401 : 503,
              { error: verified.reason === 'rejected' ? 'core_sign_in_required' : 'core_unavailable' });
            return;
          }
          const session = await openSession(db, await resolveParticipant(db, verified.identity));
          reply(res, 201, { token: session.token, expiresAt: session.expiresAt.toISOString() });
          return;
        }
        if (req.method === 'DELETE') {
          if (token) await closeSession(db, token);
          reply(res, 204);
          return;
        }
        reply(res, 405, { error: 'method_not_allowed' }, { Allow: 'POST, DELETE' });
        return;
      }

      if (path === '/v1/sources/square/alerts') {
        const participant = token ? await authenticateSession(db, token) : null;
        if (!participant) { reply(res, 401, { error: 'sign_in_required' }); return; }
        if (req.method === 'DELETE') {
          const fingerprint = req.headers['x-checkout-device'];
          if (await readBody(req) !== '' || (fingerprint !== undefined &&
              (typeof fingerprint !== 'string' || !/^[a-f0-9]{64}$/.test(fingerprint)))) {
            reply(res, 400, { error: 'invalid_input' }); return;
          }
          await setCheckoutDevice(db, participant, null, fingerprint);
        } else if (req.method === 'PUT') {
          if (!/^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(req.headers['content-type'] ?? '')) { reply(res, 415, { error: 'json_required' }); return; }
          const raw = await readBody(req);
          const match = raw && /^\{"consent":"checkout-alerts-v1","environment":"(sandbox|production)","device":"((?:[0-9a-f]{2}){16,92})"\}$/.exec(raw);
          if (!match) { reply(res, 400, { error: 'invalid_input' }); return; }
          if (pushEnvironment !== match[1]) { reply(res, 503, { error: 'alerts_unavailable' }); return; }
          await setCheckoutDevice(db, participant, match[2]!);
        } else {
          reply(res, 405, { error: 'method_not_allowed' }, { Allow: 'PUT, DELETE' }); return;
        }
        reply(res, 204);
        return;
      }

      if (path === '/v1/sources/square') {
        const participantId = token ? await authenticateSession(db, token) : null;
        if (!participantId) { reply(res, 401, { error: 'sign_in_required' }); return; }
        const fingerprint = req.headers['x-checkout-device'];
        if (fingerprint !== undefined && (typeof fingerprint !== 'string' || !/^[0-9a-f]{64}$/.test(fingerprint))) {
          reply(res, 400, { error: 'invalid_input' }); return;
        }
        if (req.method === 'POST') {
          if (!squareKey) { reply(res, 503, { error: 'pairing_unavailable' }); return; }
          if (!/^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(req.headers['content-type'] ?? '')) {
            reply(res, 415, { error: 'json_required' }); return;
          }
          const match = /^\{"pass":"(sq1_[a-zA-Z0-9_-]{70})"\}$/.exec(await readBody(req) ?? '');
          const pass = match && openSquarePass(match[1]!, squareKey);
          if (!pass) { reply(res, 400, { error: 'invalid_pass' }); return; }
          await linkSource(db, { participantId, source: 'square', subjectRef: pass.subjectRef }, pass);
        } else if (req.method === 'DELETE' || req.method === 'GET') {
          if (await readBody(req) !== '') { reply(res, 400, { error: 'invalid_input' }); return; }
          if (req.method === 'DELETE') await unlinkSource(db, participantId, 'square');
        } else {
          reply(res, 405, { error: 'method_not_allowed' }, { Allow: 'GET, POST, DELETE' }); return;
        }
        // Keep disconnect and pending reviews available even if enrollment is paused.
        const linked = await db.selectFrom('source_links').select('id').where('source', '=', 'square')
          .where('participant_id', '=', participantId).where('unlinked_at', 'is', null).executeTakeFirst();
        // A second phone can see that alerts are active, but never receives
        // the existing destination or its fingerprint. Older clients omit the header.
        const pushAvailable = pushEnvironment === 'sandbox' || pushEnvironment === 'production';
        const destination = linked && pushAvailable
          ? (await sql<{ same: boolean }>`SELECT encode(sha256(convert_to(device, 'UTF8')), 'hex') = ${fingerprint ?? ''} AS same
              FROM checkout_alerts WHERE link_id = ${linked.id} AND expires_at > now()`.execute(db)).rows[0]
          : undefined;
        const alerts = linked && pushAvailable ? !!destination : undefined;
        reply(res, 200, { available: !!squareKey, linked: !!linked, alerts,
          pushAvailable: pushAvailable || undefined, thisPhone: fingerprint && alerts ? destination?.same : undefined,
          offers: (await listOffers(db, participantId, 0, 100, 'square')).map(publicOffer) });
        return;
      }

      // The phone uses this account-specific value to unlock its private timeline.
      // No timeline entries, filenames or device identifiers travel in either direction.
      if (path === '/v1/local-history') {
        if (req.method !== 'GET') { reply(res, 405, { error: 'method_not_allowed' }, { Allow: 'GET' }); return; }
        const participantId = token ? await authenticateSession(db, token) : null;
        if (!participantId) { reply(res, 401, { error: 'sign_in_required' }); return; }
        if (await readBody(req) !== '') { reply(res, 400, { error: 'invalid_input' }); return; }
        const scope = createHash('sha256').update('consumer/local-history/v1/' + participantId).digest('base64');
        reply(res, 200, { scope });
        return;
      }

      const offer = offerPath.exec(path);
      const route = path === '/v1/shopping-offer' ? 'shopping' : path === '/v1/offers' ? 'inbox' : path === '/v1/credits' ? 'credits'
        : offer ? (offer[2] ? 'decision' : 'offer') : null;
      if (!route) { reply(res, 404, { error: 'not_found' }); return; }
      const expected = route === 'decision' || route === 'shopping' ? 'POST' : 'GET';
      if (req.method !== expected) { reply(res, 405, { error: 'method_not_allowed' }, { Allow: expected }); return; }
      const participantId = token ? await authenticateSession(db, token) : null;
      if (!participantId) { reply(res, 401, { error: 'sign_in_required' }); return; }

      if (route === 'shopping') {
        if (await readBody(req) !== '') { reply(res, 400, { error: 'invalid_input' }); return; }
        if (!await shoppingAvailable(db)) { reply(res, 503, { error: 'study_unavailable' }); return; }
        reply(res, 200, publicOffer(await shoppingOffer(db, participantId)));
        return;
      }
      if (route === 'inbox') {
        reply(res, 200, { offers: (await listOffers(db, participantId)).map(publicOffer) });
        return;
      }
      if (route === 'credits') {
        const summary = await creditSummary(db, participantId);
        reply(res, 200, {
          balanceCents: summary.balanceCents, currency: summary.currency, simulated: true,
          credits: summary.credits.map(credit => ({
            offerId: credit.offerId, amountCents: credit.amountCents, recordedAt: credit.recordedAt.toISOString(),
          })),
        });
        return;
      }
      const offerId = offer![1]!.toLowerCase();
      if (route === 'offer') {
        reply(res, 200, publicOffer(await getOffer(db, participantId, offerId)));
        return;
      }
      if (!/^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(req.headers['content-type'] ?? '')) {
        reply(res, 415, { error: 'json_required' });
        return;
      }
      const body = parseDecision(await readBody(req));
      if (!body) { reply(res, 400, { error: 'invalid_input' }); return; }
      reply(res, 200, publicOffer(await decideOffer(db, { participantId, offerId, ...body })));
    } catch (error) {
      if (error instanceof StoreError) {
        const statuses = { not_found: 404, invalid_input: 400, conflict: 409, expired: 410, withdrawn: 410 };
        reply(res, statuses[error.code], { error: error.code });
        return;
      }
      reply(res, 500, { error: 'service_unavailable' });
    }
  });
}

async function main(): Promise<void> {
  const url = process.env.DATABASE_URL;
  if (!url) throw new Error('Set DATABASE_URL.');
  const origin = coreApiOrigin(process.env.CORE_API_URL);
  const host = process.env.HOST || '127.0.0.1';
  const port = Number(process.env.PORT || 4319);
  const db = openDatabase(url);
  try {
    await sql`SELECT 1 FROM participant_erasures, consumer_sessions, checkout_alerts LIMIT 0`.execute(db).catch((error: unknown) => {
      // 42P01: a relation from the latest migration is missing.
      if (error && typeof error === 'object' && 'code' in error && error.code === '42P01') {
        throw Object.assign(new Error('Consumer schema is not current'), { code: 'SCHEMA_NOT_MIGRATED' });
      }
      throw error;
    });
    const server = createConsumerServer({ db, verifyCore: coreVerifier(origin), squareKey: pairingKey(process.env.SQUARE_PAIRING_KEY),
      pushEnvironment: process.env.APNS_ENV });
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(port, host, resolve);
    });
    console.log(`Consumer API listening on http://${host}:${port}, verifying sign-ins with ${origin}`);
    const stop = () => server.close(() => { void db.destroy(); });
    process.once('SIGINT', stop);
    process.once('SIGTERM', stop);
  } catch (error) {
    await db.destroy();
    throw error;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((error: unknown) => {
    // Driver messages can carry connection details; report only a short code.
    const code = error && typeof error === 'object' && 'code' in error ? error.code : undefined;
    const safeCode = typeof code === 'string' && /^[A-Z0-9_]{3,24}$/.test(code) ? code : 'UNKNOWN';
    console.error(safeCode === 'SCHEMA_NOT_MIGRATED'
      ? 'Consumer API startup failed: run npm run db:migrate as the schema owner first.'
      : 'Consumer API startup failed (' + safeCode + '). Check DATABASE_URL, CORE_API_URL and the port.');
    process.exitCode = 1;
  });
}
