import { readFile } from 'node:fs/promises';
import { createServer, request as httpRequest } from 'node:http';
import type { IncomingMessage } from 'node:http';
import { request as httpsRequest } from 'node:https';
import { pathToFileURL } from 'node:url';
import { readBody, reply } from '../../packages/sources/http.ts';
import { encodeRelay, RelayConfigError, relayKeyFromEnv, relayPath, relaySignatureHeader, relayTimestampHeader } from '../../packages/sources/relay.ts';
import { readSquareEvent, SourceConfigError, squareConfigFromEnv, squareMaxBodyBytes, squareSignatureHeader } from '../../packages/sources/square.ts';
import type { SquareConfig, SquareSignal } from '../../packages/sources/square.ts';

export const squareWebhookPath = '/sources/square/webhook';
type EligibleSignal = Extract<SquareSignal, { kind: 'purchase' | 'refund' }>;
type EligibilityLookup = (purchaseRef: string, eventTime: Date) => string | undefined | Promise<string | undefined>;
const reference = /^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

export interface MerchantOptions {
  square: SquareConfig;
  relayUrl: string;
  relayKey: string;
  /** Merchant checkout authorizes this purchase and subject together, before webhook delivery. */
  eligibleSubjectForPurchase: EligibilityLookup;
  now?: () => Date;
}

/** The merchant atomically replaces the file. Every request sees a complete, current version or fails closed. */
export function eligibilityFromFile(path: string): EligibilityLookup {
  return async (purchaseRef, eventTime) => {
    const snapshot = JSON.parse(await readFile(path, 'utf8'));
    if (!snapshot || typeof snapshot !== 'object' || Object.keys(snapshot).length !== 2 ||
        typeof snapshot.completeThrough !== 'string' || !Array.isArray(snapshot.purchases)) {
      throw new SourceConfigError('Invalid merchant eligibility file.');
    }
    const through = new Date(snapshot.completeThrough);
    if (!Number.isFinite(through.getTime()) || through.toISOString() !== snapshot.completeThrough || through.getTime() > Date.now()) {
      throw new SourceConfigError('Invalid merchant eligibility watermark.');
    }
    const eligible = new Map<string, string>();
    for (const row of snapshot.purchases) {
      if (!row || typeof row !== 'object' || Array.isArray(row) || Object.keys(row).length !== 2 ||
          typeof row.purchaseRef !== 'string' || !reference.test(row.purchaseRef) ||
          typeof row.subjectRef !== 'string' || !reference.test(row.subjectRef) || eligible.has(row.purchaseRef)) {
        throw new SourceConfigError('Invalid merchant eligibility file.');
      }
      eligible.set(row.purchaseRef, row.subjectRef);
    }
    const subject = eligible.get(purchaseRef);
    if (!subject && eventTime > through) throw new Error('Merchant checkout has not covered this event yet.');
    return subject;
  };
}

function relayDestination(value: string): URL {
  let url: URL;
  try { url = new URL(value); } catch { throw new SourceConfigError('Invalid SOURCE_RELAY_URL.'); }
  const localDevelopment = url.protocol === 'http:' && ['127.0.0.1', '[::1]'].includes(url.hostname);
  if ((!localDevelopment && url.protocol !== 'https:') || url.pathname !== relayPath || url.search ||
      url.hash || url.username || url.password) {
    throw new SourceConfigError('SOURCE_RELAY_URL must be an HTTPS relay endpoint (HTTP only on loopback).');
  }
  return url;
}

const relayOutcomes: Readonly<Record<string, readonly string[]>> = {
  accepted: ['offer_created', 'offer_withdrawn'],
  duplicate: ['delivery', 'purchase', 'refund'],
  ignored: ['unlinked', 'refunded', 'purchase_unoffered', 'refund_without_offer', 'refund_after_expiry', 'refund_after_decision'],
};

async function forward(signal: EligibleSignal, destination: URL, key: string, now: Date) {
  const message = encodeRelay(signal, key, now);
  const request = destination.protocol === 'https:' ? httpsRequest : httpRequest;
  const response = await new Promise<IncomingMessage>((resolve, reject) => {
    const req = request(destination, {
      method: 'POST', signal: AbortSignal.timeout(5_000),
      headers: {
        'Content-Type': 'application/json', [relaySignatureHeader]: message.signature,
        [relayTimestampHeader]: message.timestamp,
      },
    }, resolve);
    req.on('error', reject).end(message.body);
  });
  // node:http does not follow redirects. Only the relay's bounded, known outcome can reach Square.
  try {
    if (response.statusCode !== 200) throw new Error('Relay unavailable.');
    const body = await readBody(response, 1024);
    const result = body && JSON.parse(body.toString('utf8'));
    if (!result || typeof result.outcome !== 'string' || !Object.hasOwn(relayOutcomes, result.outcome) ||
        !relayOutcomes[result.outcome]!.includes(result.reason)) throw new Error('Unexpected relay outcome.');
    return { outcome: result.outcome, reason: result.reason };
  } finally {
    response.destroy();
  }
}

/** Run on merchant infrastructure. This is the only HTTP endpoint that accepts a raw Square webhook. */
export function createMerchantServer(options: MerchantOptions) {
  const destination = relayDestination(options.relayUrl);
  const relayKey = relayKeyFromEnv({ SOURCE_RELAY_KEY: options.relayKey });
  const now = options.now ?? (() => new Date());
  return createServer({ maxHeaderSize: 16_384, requestTimeout: 10_000, headersTimeout: 10_000 }, async (req, res) => {
    if (req.method !== 'POST' || req.url?.split('?')[0] !== squareWebhookPath) {
      reply(res, 404, { error: 'not_found' });
      return;
    }
    try {
      const body = await readBody(req, squareMaxBodyBytes);
      if (body === null) return reply(res, 413, { error: 'too_large' });
      const signature = req.headers[squareSignatureHeader];
      const signal = readSquareEvent(options.square, body, typeof signature === 'string' ? signature : undefined, now());
      if (signal.kind === 'rejected') {
        const status = signal.reason === 'invalid_signature' ? 401 : signal.reason === 'too_large' ? 413 : 400;
        return reply(res, status, { error: signal.reason });
      }
      if (signal.kind === 'ignored') return reply(res, 200, { outcome: 'ignored', reason: signal.reason });
      const subjectRef = await options.eligibleSubjectForPurchase(signal.purchaseRef, signal.occurredAt);
      if (!subjectRef || !reference.test(subjectRef) || (signal.kind === 'purchase' && signal.subjectRef !== subjectRef)) {
        return reply(res, 200, { outcome: 'ignored', reason: 'unlinked' });
      }
      reply(res, 200, await forward(signal, destination, relayKey, now()));
    } catch {
      reply(res, 503, { error: 'service_unavailable' });
    }
  });
}

function main(): void {
  const env = process.env;
  const square = squareConfigFromEnv(env);
  const { SOURCE_RELAY_URL, SOURCE_RELAY_KEY, MERCHANT_ELIGIBLE_PURCHASES_FILE } = env;
  if (!SOURCE_RELAY_URL || !SOURCE_RELAY_KEY || !MERCHANT_ELIGIBLE_PURCHASES_FILE) {
    throw new SourceConfigError('Set SOURCE_RELAY_URL, SOURCE_RELAY_KEY and MERCHANT_ELIGIBLE_PURCHASES_FILE.');
  }
  const host = env.MERCHANT_ADAPTER_HOST ?? '127.0.0.1';
  if (host !== '127.0.0.1' && host !== '::1') throw new SourceConfigError('Bind MERCHANT_ADAPTER_HOST to loopback behind a merchant HTTPS proxy.');
  const port = Number(env.MERCHANT_ADAPTER_PORT ?? 4321);
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new SourceConfigError('Invalid MERCHANT_ADAPTER_PORT.');
  const server = createMerchantServer({
    square, relayUrl: SOURCE_RELAY_URL, relayKey: SOURCE_RELAY_KEY,
    eligibleSubjectForPurchase: eligibilityFromFile(MERCHANT_ELIGIBLE_PURCHASES_FILE),
  });
  server.listen(port, host);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(); } catch (error) {
    console.error(error instanceof SourceConfigError || error instanceof RelayConfigError ? error.message : 'Merchant adapter could not start.');
    process.exitCode = 1;
  }
}
