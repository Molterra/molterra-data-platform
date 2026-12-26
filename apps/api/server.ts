import { createServer } from 'node:http';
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

export function createConsumerServer({ db, verifyCore, signIn, deletion }: ConsumerApi) {
  const startSession = async (res: ServerResponse, issuer: string, value: string) => {
    const session = await openSession(db, await resolveParticipant(db, signInIdentity(signIn!.digestKey, issuer, value)), signInSessionTtlMs);
    reply(res, 201, { token: session.token, expiresAt: session.expiresAt.toISOString() });
  };
  const tokenSignIn = async (res: ServerResponse, issuer: string, verifyToken: TokenVerifier, token: string) => {
    const verified = await verifyToken(token);
    if (!verified.ok) {
      reply(res, verified.reason === 'rejected' ? 401 : 503,
        { error: verified.reason === 'rejected' ? 'sign_in_rejected' : 'sign_in_unavailable' });
      return;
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
      const body = parseFields(raw, [method === 'apple' ? 'identityToken' : 'idToken']);
      const token = body && Object.values(body)[0];
      if (!token) { reply(res, 400, { error: 'invalid_input' }); return true; }
      await tokenSignIn(res, method === 'apple' ? appleIssuer : googleIssuer, enabled as TokenVerifier, token);
      return true;
    }
    const body = method === 'code' ? parseFields(raw, ['email']) : parseFields(raw, ['email', 'code']);
    const email = body && normalizeEmail(body.email);
    if (!body || !email) { reply(res, 400, { error: 'invalid_input' }); return true; }
    const address = emailDigest(signIn.digestKey, email);
    if (method === 'code') {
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
          await eraseParticipant(deletion, id);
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
      const route = path === '/v1/offers' ? 'inbox' : path === '/v1/credits' ? 'credits'
        : offer ? (offer[2] ? 'decision' : 'offer') : null;
      if (!route) { reply(res, 404, { error: 'not_found' }); return; }
      const expected = route === 'decision' ? 'POST' : 'GET';
      if (req.method !== expected) { reply(res, 405, { error: 'method_not_allowed' }, { Allow: expected }); return; }
      const participantId = token ? await authenticateSession(db, token) : null;
      if (!participantId) { reply(res, 401, { error: 'sign_in_required' }); return; }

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
    await sql`SELECT 1 FROM participant_erasures, consumer_sessions, email_sign_in_codes, account_setup LIMIT 0`.execute(db).catch((error: unknown) => {
      // 42P01: a relation from the latest migration is missing.
      if (error && typeof error === 'object' && 'code' in error && error.code === '42P01') {
        throw Object.assign(new Error('Consumer schema is not current'), { code: 'SCHEMA_NOT_MIGRATED' });
      }
      throw error;
    });
    const server = createConsumerServer({ db, verifyCore: coreVerifier(origin), signIn, deletion });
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
