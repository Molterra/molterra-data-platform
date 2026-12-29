import { createServer } from 'node:http';
import { createHash } from 'node:crypto';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { pathToFileURL } from 'node:url';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import {
  authenticateSession, closeSession, creditSummary, decideOffer, discardEmailCode, getOffer, issueEmailCode, listOffers,
  eraseParticipant, openDatabase, openSession, redeemEmailCode, resolveParticipant, signInSessionTtlMs, StoreError,
} from '../../packages/db/index.ts';
import type { Database, Offer, PurchaseCategory } from '../../packages/db/index.ts';
import { coreApiOrigin, coreVerifier } from './core-identity.ts';
import { linkSource, unlinkSource } from '../../packages/db/sources.ts';
import { openSquarePass, pairingKey } from '../../packages/sources/pairing.ts';
import { shoppingAvailable, shoppingOffer } from './shopping.ts';
import { setCheckoutDevice } from '../../packages/db/checkout-alerts.ts';
import type { CoreVerifier } from './core-identity.ts';
import {
  appleIssuer, codeDigest, emailDigest, emailIssuer, googleIssuer, newCode, normalizeEmail, signInFromEnv, signInIdentity,
} from './sign-in.ts';
import type { SignIn, TokenVerifier } from './sign-in.ts';
import { accountTerms, canErase, parseAccount, readAccount, saveAccount } from './account.ts';

const maxBodyBytes = 256;
// Apple and Google ID tokens are one to two kilobytes.
const maxSignInBodyBytes = 8192;
const maxTokenLength = 4096;
const offerPath = /^\/v1\/offers\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(\/decision)?$/i;
type DecisionBody = { decision: 'accept'; category: PurchaseCategory } | { decision: 'decline' };

export interface ConsumerApi {
  db: Kysely<Database>;
  verifyCore: CoreVerifier;
  squareKey?: Buffer;
  pushEnvironment?: string;
  /** Apple, Google and email-code sign-in. Omitted: those routes answer 404. */
  signIn?: SignIn;
  deletion?: Kysely<Database>;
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

async function readBody(req: IncomingMessage, limit = maxBodyBytes): Promise<string | null> {
  const chunks: Buffer[] = [];
  let length = 0;
  for await (const chunk of req.iterator({ destroyOnReturn: false })) {
    length += Buffer.byteLength(chunk);
    if (length > limit) {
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

const jsonType = /^application\/json(?:\s*;\s*charset=utf-8)?$/i;

/** A JSON object holding exactly the named string fields, or null. */
export function parseFields<K extends string>(raw: string | null, names: readonly K[]): Record<K, string> | null {
  if (raw === null) return null;
  let value: unknown;
  try { value = JSON.parse(raw); } catch { return null; }
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const fields = value as Record<string, unknown>;
  if (Object.keys(fields).length !== names.length || !names.every(name => typeof fields[name] === 'string')) return null;
  return fields as Record<K, string>;
}

export function createConsumerServer({ db, verifyCore, squareKey, pushEnvironment, signIn, deletion }: ConsumerApi) {
  // Never trust a caller-supplied forwarded address. Keep a bounded local
  // budget for direct peers, in addition to the shared database sender limit.
  const peers = new Map<string, number[]>();
  function allowCodeRequest(req: IncomingMessage): boolean {
    const now = Date.now();
    const since = now - 60_000;
    const key = req.socket.remoteAddress ?? 'unknown';
    for (const [address, times] of peers) if (times.at(-1)! <= since) peers.delete(address);
    if (!peers.has(key) && peers.size >= 1024) return false;
    const attempts = (peers.get(key) ?? []).filter(stamp => stamp > since);
    if (attempts.length >= 15) return false;
    peers.set(key, [...attempts, now]);
    return true;
  }
  const startSession = async (res: ServerResponse, issuer: string, value: string) => {
    const session = await openSession(db, await resolveParticipant(db, signInIdentity(signIn!.digestKey, issuer, value)), signInSessionTtlMs);
    reply(res, 201, { token: session.token, expiresAt: session.expiresAt.toISOString() });
  };
  const tokenSignIn = async (res: ServerResponse, issuer: string, verifyToken: TokenVerifier, token: string, nonce?: string) => {
    const verified = await verifyToken(token);
    if (!verified.ok) {
      reply(res, verified.reason === 'rejected' ? 401 : 503,
        { error: verified.reason === 'rejected' ? 'sign_in_rejected' : 'sign_in_unavailable' });
      return;
    }
    if (issuer === appleIssuer) {
      const digest = nonce && createHash('sha256').update(nonce).digest('hex');
      if (!digest || verified.nonce !== digest ||
          !(await sql<{ ok: boolean }>`SELECT consume_apple_challenge(${digest}) AS ok`.execute(db)).rows[0]?.ok) {
        reply(res, 401, { error: 'sign_in_rejected' });
        return;
      }
    }
    await startSession(res, issuer, verified.subject);
  };
  // Returns true when the request was one of the Apple, Google or email-code routes.
  const handleSignIn = async (req: IncomingMessage, res: ServerResponse, path: string): Promise<boolean> => {
    const method = path === '/v1/session/apple' ? 'apple' : path === '/v1/session/google' ? 'google'
      : path === '/v1/session/email/code' ? 'code' : path === '/v1/session/email' ? 'email' : null;
    if (!method) return false;
    const enabled = signIn && (method === 'apple' ? signIn.apple : method === 'google' ? signIn.google : signIn.sendCode);
    if (!signIn || !enabled) { reply(res, 404, { error: 'not_found' }); return true; }
    if (req.method !== 'POST') { reply(res, 405, { error: 'method_not_allowed' }, { Allow: 'POST' }); return true; }
    if (!jsonType.test(req.headers['content-type'] ?? '')) { reply(res, 415, { error: 'json_required' }); return true; }
    const raw = await readBody(req, maxSignInBodyBytes);
    if (method === 'apple' || method === 'google') {
      const apple = method === 'apple';
      const body = parseFields(raw, apple ? ['identityToken', 'nonce'] : ['idToken']);
      const token = apple ? body?.identityToken : body?.idToken;
      if (!token || (apple && !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(body!.nonce))) {
        reply(res, 400, { error: 'invalid_input' }); return true;
      }
      await tokenSignIn(res, apple ? appleIssuer : googleIssuer, enabled as TokenVerifier, token, body?.nonce);
      return true;
    }
    const body = method === 'code' ? parseFields(raw, ['email']) : parseFields(raw, ['email', 'code']);
    const email = body && normalizeEmail(body.email);
    if (!body || !email) { reply(res, 400, { error: 'invalid_input' }); return true; }
    const address = emailDigest(signIn.digestKey, email);
    if (method === 'code') {
      if (!allowCodeRequest(req)) { reply(res, 202, {}); return true; }
      const code = newCode();
      const stored = codeDigest(signIn.digestKey, email, code);
      // A request within a minute of the last one sends nothing and gets the same answer.
      if (await issueEmailCode(db, address, stored) && !await signIn.sendCode!(email, code)) {
        await discardEmailCode(db, address, stored);
        reply(res, 503, { error: 'sign_in_unavailable' });
        return true;
      }
      reply(res, 202, {});
      return true;
    }
    const code = (body as { code?: string }).code ?? '';
    if (!/^[0-9]{6}$/.test(code) || !await redeemEmailCode(db, address, codeDigest(signIn.digestKey, email, code))) {
      reply(res, 401, { error: 'sign_in_rejected' });
      return true;
    }
    await startSession(res, emailIssuer, email);
    return true;
  };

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

      if (await handleSignIn(req, res, path)) return;
      if (path === '/v1/account' && signIn && deletion) {
        const id = token ? await authenticateSession(db, token) : null;
        if (!id || !await db.selectFrom('participant_identities').select('participant_id')
          .where('participant_id', '=', id).where('issuer', 'in', [appleIssuer, googleIssuer, emailIssuer]).executeTakeFirst()) {
          reply(res, 401, { error: 'sign_in_required' });
          return;
        }
        if ((req.method === 'DELETE' || req.method === 'PUT') && !await canErase(db, deletion)) {
          reply(res, 503, { error: 'erasure_unavailable' });
          return;
        }
        if (req.method === 'DELETE') {
          await deletion.transaction().execute(async tx => {
            const { analyticsIds } = await eraseParticipant(tx, id);
            if (analyticsIds.length) {
              await sql`INSERT INTO pending_analytics_erasure(analytics_id)
                SELECT unnest(${analyticsIds}::uuid[]) ON CONFLICT DO NOTHING`.execute(tx);
            }
          });
          reply(res, 204);
        } else if (req.method === 'GET') {
          reply(res, 200, { account: await readAccount(db, id), accountTerms });
        } else if (req.method === 'PUT') {
          if (!jsonType.test(req.headers['content-type'] ?? '')) { reply(res, 415, { error: 'json_required' }); return; }
          const account = parseAccount(await readBody(req, 2048));
          if (!account) { reply(res, 400, { error: 'invalid_input' }); return; }
          reply(res, 200, { account: await saveAccount(db, id, account) });
        } else {
          reply(res, 405, { error: 'method_not_allowed' }, { Allow: 'GET, PUT, DELETE' });
        }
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
      if (!jsonType.test(req.headers['content-type'] ?? '')) {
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
  const signIn = signInFromEnv(process.env);
  const host = process.env.HOST || '127.0.0.1';
  const port = Number(process.env.PORT || 4319);
  const db = openDatabase(url);
  const deletion = process.env.DELETION_DATABASE_URL ? openDatabase(process.env.DELETION_DATABASE_URL) : undefined;
  const shutdown = () => Promise.all([db.destroy(), deletion?.destroy()]);
  try {
    await sql`SELECT 'reserve_sign_in_mail()'::regprocedure, 'consume_apple_challenge(text)'::regprocedure FROM participant_erasures, consumer_sessions, checkout_alerts, email_sign_in_codes, account_setup LIMIT 0`.execute(db).catch((error: unknown) => {
      // A required relation (42P01) or function (42883) is missing.
      if (error && typeof error === 'object' && 'code' in error && (error.code === '42P01' || error.code === '42883')) {
        throw Object.assign(new Error('Consumer schema is not current'), { code: 'SCHEMA_NOT_MIGRATED' });
      }
      throw error;
    });
    const server = createConsumerServer({ db, verifyCore: coreVerifier(origin), signIn, deletion, squareKey: pairingKey(process.env.SQUARE_PAIRING_KEY),
      pushEnvironment: process.env.APNS_ENV });
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(port, host, resolve);
    });
    console.log(`Consumer API listening on http://${host}:${port}, verifying sign-ins with ${origin}`);
    const stop = () => server.close(() => { void shutdown(); });
    process.once('SIGINT', stop);
    process.once('SIGTERM', stop);
  } catch (error) {
    await shutdown();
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
