import { randomUUID } from 'node:crypto';
import { demoRewardCents, demoCategory, demoHttpHost as host, demoHttpPort as port, demoCurrentUrl } from '../../packages/contracts/demo.ts';
import { createServer } from 'node:http';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { pathToFileURL } from 'node:url';
import type { Kysely } from 'kysely';
import { createOffer, decideOffer, getOffer, migrate, openDatabase, StoreError } from '../../packages/db/index.ts';
import type { Database, Offer } from '../../packages/db/index.ts';

const maxBodyBytes = 256;
type Decision = 'accept' | 'decline';

export function localDatabaseUrl(value: string | undefined): string {
  const invalid = () => new Error('Use a local disposable PostgreSQL DATABASE_URL for the simulator.');
  if (!value) throw invalid();
  let url: URL;
  try { url = new URL(value); } catch { throw invalid(); }
  if (!['postgres:', 'postgresql:'].includes(url.protocol) || url.hash) throw invalid();
  // Validate both the authority and the libpq-style host override. Reject other
  // options so a connection string cannot silently select a different host.
  for (const key of url.searchParams.keys()) {
    if (!['host', 'port'].includes(key) || url.searchParams.getAll(key).length !== 1) throw invalid();
  }
  const local = ['127.0.0.1', 'localhost', '[::1]', '::1'];
  const override = url.searchParams.get('host');
  if (url.hostname && !local.includes(url.hostname)) throw invalid();
  if (override !== null && !local.includes(override) && !/^\/(?!\/)[^\0,]*$/.test(override)) throw invalid();
  if (!url.hostname && !override) throw invalid();
  const portOverride = url.searchParams.get('port');
  if (portOverride !== null && (!/^\d{1,5}$/.test(portOverride) || +portOverride < 1 || +portOverride > 65535)) {
    throw invalid();
  }
  if (override === '[::1]') url.searchParams.set('host', '::1');
  return url.toString();
}

interface DemoSource {
  current(): Promise<Offer>;
  decide(value: Decision): Promise<Offer>;
}

export async function seedDemo(db: Kysely<Database>): Promise<DemoSource> {
  const participantId = randomUUID();
  const offer = await createOffer(db, {
    participantId, sourceEventId: randomUUID(), rewardCents: demoRewardCents,
    expiresAt: new Date(Date.now() + 86_400_000),
  });
  return {
    current: () => getOffer(db, participantId, offer.id),
    decide: decision => decision === 'accept'
      ? decideOffer(db, { participantId, offerId: offer.id, decision, category: demoCategory })
      : decideOffer(db, { participantId, offerId: offer.id, decision }),
  };
}

function publicOffer(offer: Offer) {
  return {
    offerId: offer.id, status: offer.status, rewardCents: offer.rewardCents, currency: offer.currency,
    expiresAt: offer.expiresAt.toISOString(), terms: {
      version: offer.terms.version, recipient: offer.terms.recipient, purpose: offer.terms.purpose,
      retentionDays: offer.terms.retentionDays, fields: offer.terms.fields,
    },
  };
}

function reply(res: ServerResponse, status: number, body: unknown): void {
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  });
  res.end(JSON.stringify(body));
}

async function readDecision(req: IncomingMessage): Promise<Decision | null> {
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
  // This route accepts exactly one JSON field. Matching the two permitted
  // tokens also rejects duplicate keys, which JSON.parse otherwise collapses.
  const match = /^[\x20\t\r\n]*\{[\x20\t\r\n]*"decision"[\x20\t\r\n]*:[\x20\t\r\n]*"(accept|decline)"[\x20\t\r\n]*\}[\x20\t\r\n]*$/.exec(Buffer.concat(chunks).toString('utf8'));
  return match?.[1] === 'accept' || match?.[1] === 'decline' ? match[1] : null;
}

export function createDemoServer(source: DemoSource) {
  const server = createServer({ maxHeaderSize: 8192, requestTimeout: 5_000, headersTimeout: 5_000 }, async (req, res) => {
    const address = server.address();
    const expected = address && typeof address === 'object' ? host + ':' + address.port : '';
    if (req.headers.host !== expected || req.headers.origin !== undefined || req.headers['sec-fetch-site'] !== undefined) {
      reply(res, 403, { error: 'local_client_required' });
      return;
    }
    try {
      if (req.method === 'GET' && req.url === '/demo/current') {
        reply(res, 200, publicOffer(await source.current()));
        return;
      }
      if (req.method !== 'POST' || req.url !== '/demo/current/decision') {
        reply(res, 404, { error: 'not_found' });
        return;
      }
      if (!/^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(req.headers['content-type'] ?? '')) {
        reply(res, 415, { error: 'json_required' });
        return;
      }
      const decision = await readDecision(req);
      if (!decision) {
        reply(res, 400, { error: 'invalid_input' });
        return;
      }
      const expectedOffer = req.headers['if-match'];
      if (expectedOffer === undefined) {
        reply(res, 428, { error: 'offer_reference_required' });
        return;
      }
      // Each server binds its source to one immutable quote for the full process lifetime.
      if (expectedOffer !== '"' + (await source.current()).id + '"') {
        reply(res, 412, { error: 'offer_changed' });
        return;
      }
      reply(res, 200, publicOffer(await source.decide(decision)));
    } catch (error) {
      if (error instanceof StoreError) {
        const statuses = { not_found: 404, invalid_input: 400, conflict: 409, expired: 410, withdrawn: 410 };
        reply(res, statuses[error.code], { error: error.code });
        return;
      }
      reply(res, 500, { error: 'service_unavailable' });
    }
  });
  return server;
}

async function main(): Promise<void> {
  const db = openDatabase(localDatabaseUrl(process.env.DATABASE_URL));
  try {
    await migrate(db);
    const server = createDemoServer(await seedDemo(db));
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(port, host, resolve);
    });
    console.log('Synthetic simulator offer available at ' + demoCurrentUrl);
    const stop = () => server.close(() => { void db.destroy(); });
    process.once('SIGINT', stop);
    process.once('SIGTERM', stop);
  } catch (error) {
    await db.destroy();
    throw error;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(() => {
    console.error('Simulator API startup failed. Check the local disposable DATABASE_URL and availability of port 4319.');
    process.exitCode = 1;
  });
}
