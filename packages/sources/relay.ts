import { createHmac, timingSafeEqual } from 'node:crypto';
import type { SquareSignal } from './square.ts';

export const relayPath = '/v1/sources/square/signals';
export const relaySignatureHeader = 'x-molterra-relay-signature';
export const relayTimestampHeader = 'x-molterra-relay-timestamp';
export const relayMaxBytes = 512;
const clockSkewMs = 5 * 60_000;
const maxPurchaseAgeMs = 24 * 3_600_000;
const opaqueRef = /^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

type EligibleSignal = Extract<SquareSignal, { kind: 'purchase' | 'refund' }>;
type RelayResult = EligibleSignal | { kind: 'rejected'; reason: 'invalid_signature' | 'malformed' | 'clock_skew' | 'late' };

export class RelayConfigError extends Error {}

export function relayKeyFromEnv(env: NodeJS.ProcessEnv): string {
  const key = env.SOURCE_RELAY_KEY;
  if (!key || Buffer.byteLength(key) < 32) throw new RelayConfigError('Set SOURCE_RELAY_KEY to a dedicated key of at least 32 bytes.');
  return key;
}

function digest(body: string | Buffer, key: string, timestamp: string): Buffer {
  return createHmac('sha256', key).update('POST ' + relayPath + '\n' + timestamp + '\n').update(body).digest();
}

function serialize(signal: EligibleSignal): string {
  // Explicit projection also drops extra properties supplied by other JavaScript callers.
  const { kind, deliveryRef, purchaseRef } = signal;
  if (kind === 'refund') return JSON.stringify({ kind, deliveryRef, purchaseRef });
  return JSON.stringify({
    kind, deliveryRef, purchaseRef, subjectRef: signal.subjectRef,
    occurredAt: signal.occurredAt.toISOString(), paymentCreatedAt: signal.paymentCreatedAt.toISOString(),
  });
}

export function encodeRelay(signal: EligibleSignal, key: string, now: Date) {
  const body = serialize(signal);
  const timestamp = String(now.getTime());
  return { body, timestamp, signature: digest(body, key, timestamp).toString('hex') };
}

const isRef = (value: unknown): value is string => typeof value === 'string' && opaqueRef.test(value);

export function decodeRelay(
  body: Buffer, timestamp: string | string[] | undefined, signature: string | string[] | undefined, key: string, now: Date,
): RelayResult {
  if (typeof timestamp !== 'string' || !/^\d{13}$/.test(timestamp)
      || typeof signature !== 'string' || !/^[a-f0-9]{64}$/.test(signature)
      || !timingSafeEqual(digest(body, key, timestamp), Buffer.from(signature, 'hex'))
      || Math.abs(now.getTime() - Number(timestamp)) > clockSkewMs) {
    return { kind: 'rejected', reason: 'invalid_signature' };
  }
  let value: unknown;
  try { value = JSON.parse(body.toString('utf8')); }
  catch { return { kind: 'rejected', reason: 'malformed' }; }
  const malformed = { kind: 'rejected', reason: 'malformed' } as const;
  if (!value || typeof value !== 'object') return malformed;
  const { kind, deliveryRef, purchaseRef, subjectRef, occurredAt, paymentCreatedAt } = value as Record<string, unknown>;
  if (!isRef(deliveryRef) || !isRef(purchaseRef)) return malformed;
  let signal: EligibleSignal;
  if (kind === 'refund') {
    signal = { kind, deliveryRef, purchaseRef };
  } else if (kind === 'purchase' && isRef(subjectRef) && typeof occurredAt === 'string' && typeof paymentCreatedAt === 'string') {
    const event = new Date(occurredAt);
    const payment = new Date(paymentCreatedAt);
    if (!Number.isFinite(event.getTime()) || !Number.isFinite(payment.getTime())) return malformed;
    if (payment > event || event.getTime() - now.getTime() > clockSkewMs) return { kind: 'rejected', reason: 'clock_skew' };
    if (now.getTime() - payment.getTime() > maxPurchaseAgeMs) return { kind: 'rejected', reason: 'late' };
    signal = { kind, deliveryRef, purchaseRef, subjectRef, occurredAt: event, paymentCreatedAt: payment };
  } else {
    return malformed;
  }
  // A single canonical wire representation rejects unknown fields, duplicate keys and noncanonical dates.
  return body.equals(Buffer.from(serialize(signal))) ? signal : malformed;
}
