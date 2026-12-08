import { createServer } from 'node:http';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { pathToFileURL } from 'node:url';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import { pilotRewardCents } from '../../packages/contracts/demo.ts';
import { openDatabase } from '../../packages/db/index.ts';
import type { Database } from '../../packages/db/index.ts';
import { recordIgnored, recordPurchase, recordRefund, recordRejected } from '../../packages/db/sources.ts';
import type { IntakeResult } from '../../packages/db/sources.ts';
import { readSquareEvent, SourceConfigError, squareConfigFromEnv, squareMaxBodyBytes, squareSignatureHeader } from '../../packages/sources/square.ts';
import type { SquareConfig } from '../../packages/sources/square.ts';

export const squareWebhookPath = '/sources/square/webhook';

export interface IntakeOptions {
  square: SquareConfig;
  rewardCents: number;
  offerTtlMs: number;
  now?: () => Date;
}

function reply(res: ServerResponse, status: number, body: unknown): void {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(JSON.stringify(body));
}

async function readBody(req: IncomingMessage): Promise<Buffer | null> {
  const declared = Number(req.headers['content-length']);
  if (Number.isFinite(declared) && declared > squareMaxBodyBytes) {
    req.resume();
    return null;
  }
  const chunks: Buffer[] = [];
  let length = 0;
  for await (const chunk of req.iterator({ destroyOnReturn: false })) {
    length += Buffer.byteLength(chunk);
    if (length > squareMaxBodyBytes) {
      req.resume();
      return null;
    }
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

/** Answers 2xx for every verified delivery so Square stops retrying; 5xx only when the store failed. */
export function createSourceServer(db: Kysely<Database>, options: IntakeOptions) {
  const now = options.now ?? (() => new Date());
  return createServer({ maxHeaderSize: 16_384, requestTimeout: 10_000, headersTimeout: 10_000 }, async (req, res) => {
    if (req.method !== 'POST' || req.url?.split('?')[0] !== squareWebhookPath) {
      reply(res, 404, { error: 'not_found' });
      return;
    }
    try {
      const body = await readBody(req);
      const header = req.headers[squareSignatureHeader];
      const signal = body === null
        ? { kind: 'rejected' as const, reason: 'too_large' as const }
        : readSquareEvent(options.square, body, typeof header === 'string' ? header : undefined, now());
      let result: IntakeResult;
      switch (signal.kind) {
        case 'rejected': {
          await recordRejected(db, 'square', signal.reason);
          const status = signal.reason === 'invalid_signature' ? 401 : signal.reason === 'too_large' ? 413 : 400;
          reply(res, status, { error: signal.reason });
          return;
        }
        case 'ignored':
          result = await recordIgnored(db, 'square', signal.deliveryRef, signal.reason);
          break;
        case 'purchase':
          result = await recordPurchase(db, {
            source: 'square', deliveryRef: signal.deliveryRef, purchaseRef: signal.purchaseRef,
            subjectRef: signal.subjectRef, occurredAt: signal.occurredAt,
            rewardCents: options.rewardCents, offerTtlMs: options.offerTtlMs,
          });
          break;
        case 'refund':
          result = await recordRefund(db, { source: 'square', deliveryRef: signal.deliveryRef, purchaseRef: signal.purchaseRef });
          break;
      }
      // The sender learns only the outcome code; offer IDs stay with the participant's inbox.
      reply(res, 200, { outcome: result.outcome, reason: result.reason });
    } catch {
      reply(res, 503, { error: 'service_unavailable' });
    }
  });
}

async function main(): Promise<void> {
  const url = process.env.DATABASE_URL;
  if (!url) throw new SourceConfigError('Set DATABASE_URL to the consumer database.');
  const square = squareConfigFromEnv(process.env);
  const port = Number(process.env.SOURCE_INTAKE_PORT ?? 4320);
  const host = process.env.SOURCE_INTAKE_HOST ?? '127.0.0.1';
  const db = openDatabase(url);
  try {
    await sql`SELECT 1 FROM participant_erasures, source_links LIMIT 0`.execute(db).catch((error: unknown) => {
      if (error && typeof error === 'object' && 'code' in error && error.code === '42P01') {
        throw new SourceConfigError('Consumer schema is not current; run npm run db:migrate as the schema owner first.');
      }
      throw error;
    });
    const server = createSourceServer(db, { square, rewardCents: pilotRewardCents, offerTtlMs: 24 * 3_600_000 });
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(port, host, resolve);
    });
    console.log('Square intake listening on ' + host + ':' + port + squareWebhookPath);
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
    console.error(error instanceof SourceConfigError
      ? error.message : 'Square intake startup failed. Check DATABASE_URL and the intake port.');
    process.exitCode = 1;
  });
}
