import { createHmac, timingSafeEqual } from 'node:crypto';

/**
 * Square webhook adapter. It verifies the signature, applies the completed-purchase
 * filter and replaces every Square identifier with a keyed digest. The returned
 * signal is the only thing that leaves this module: no amounts, receipts, merchant
 * or customer details, and no raw Square IDs.
 */
export interface SquareConfig {
  /** Signature key of the webhook subscription. */
  signatureKey: string;
  /** Notification URL exactly as registered with Square; it is part of the signed payload. */
  notificationUrl: string;
  /** The one merchant that agreed to the pilot. Events for any other merchant are discarded. */
  merchantId: string;
  /** Secret for the keyed digests that stand in for Square identifiers. */
  referenceKey: string;
  /** Maximum age of an original payment for a checkout-time offer. */
  lateAfterMs: number;
}

export const squareSignatureHeader = 'x-square-hmacsha256-signature';
export const squareMaxBodyBytes = 64 * 1024;
const clockSkewMs = 5 * 60_000;

export type RejectedReason = 'invalid_signature' | 'malformed' | 'too_large' | 'clock_skew';
export type IgnoredReason = 'event_type' | 'merchant' | 'not_completed' | 'no_customer' | 'unknown_payment_time' | 'late' | 'refund_not_effective';

export type SquareSignal =
  | { kind: 'rejected'; reason: RejectedReason }
  | { kind: 'ignored'; deliveryRef: string; reason: IgnoredReason }
  | { kind: 'purchase'; deliveryRef: string; purchaseRef: string; subjectRef: string; occurredAt: Date; paymentCreatedAt: Date }
  | { kind: 'refund'; deliveryRef: string; purchaseRef: string };

/** Startup configuration problems; messages name variables, never values. */
export class SourceConfigError extends Error {}

export function squareConfigFromEnv(env: NodeJS.ProcessEnv): SquareConfig {
  const missing = ['SQUARE_WEBHOOK_SIGNATURE_KEY', 'SQUARE_WEBHOOK_URL', 'SQUARE_MERCHANT_ID', 'SOURCE_REFERENCE_KEY']
    .filter(name => !env[name]);
  if (missing.length) throw new SourceConfigError('Set ' + missing.join(', ') + ' for Square intake.');
  if ((env.SOURCE_REFERENCE_KEY ?? '').length < 32) throw new SourceConfigError('SOURCE_REFERENCE_KEY must be at least 32 characters.');
  let url: URL | null = null;
  try { url = new URL(env.SQUARE_WEBHOOK_URL!); } catch { /* reported below */ }
  if (url?.protocol !== 'https:') throw new SourceConfigError('SQUARE_WEBHOOK_URL must be the registered https notification URL.');
  return {
    signatureKey: env.SQUARE_WEBHOOK_SIGNATURE_KEY!, notificationUrl: env.SQUARE_WEBHOOK_URL!,
    merchantId: env.SQUARE_MERCHANT_ID!, referenceKey: env.SOURCE_REFERENCE_KEY!, lateAfterMs: 24 * 3_600_000,
  };
}

/** Square signs the notification URL followed by the raw body with HMAC-SHA256, base64 encoded. */
export function signSquareBody(signatureKey: string, notificationUrl: string, rawBody: Buffer | string): string {
  return createHmac('sha256', signatureKey).update(notificationUrl).update(rawBody).digest('base64');
}

export function verifySquareSignature(config: SquareConfig, rawBody: Buffer, signature: string | undefined): boolean {
  if (typeof signature !== 'string' || !/^[A-Za-z0-9+/]{43}=$/.test(signature)) return false;
  const expected = Buffer.from(signSquareBody(config.signatureKey, config.notificationUrl, rawBody), 'base64');
  return timingSafeEqual(expected, Buffer.from(signature, 'base64'));
}

/** Deterministic, keyed UUIDv8 for a source identifier; the identifier itself is not recoverable. */
export function sourceReference(referenceKey: string, ...parts: string[]): string {
  const digest = createHmac('sha256', referenceKey).update(parts.join('\0')).digest();
  digest[6] = (digest[6]! & 0x0f) | 0x80;
  digest[8] = (digest[8]! & 0x3f) | 0x80;
  const hex = digest.subarray(0, 16).toString('hex');
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-');
}

/** Reference the participant-link flow stores for an enrolled Square customer of the pilot merchant. */
export function squareSubjectRef(config: Pick<SquareConfig, 'referenceKey' | 'merchantId'>, customerId: string): string {
  return sourceReference(config.referenceKey, 'square', 'customer', config.merchantId, customerId);
}

const squareId = (value: unknown): value is string => typeof value === 'string' && /^[A-Za-z0-9_\-:.]{1,192}$/.test(value);
const record = (value: unknown): value is Record<string, unknown> => !!value && typeof value === 'object' && !Array.isArray(value);

// Refund time is used only at merchant checkout to distinguish a final absence from a lagging eligibility snapshot.
type ParsedSquareSignal = Exclude<SquareSignal, { kind: 'refund' }> | (Extract<SquareSignal, { kind: 'refund' }> & { occurredAt: Date });

export function readSquareEvent(config: SquareConfig, rawBody: Buffer, signature: string | undefined, now: Date): ParsedSquareSignal {
  if (rawBody.byteLength > squareMaxBodyBytes) return { kind: 'rejected', reason: 'too_large' };
  if (!verifySquareSignature(config, rawBody, signature)) return { kind: 'rejected', reason: 'invalid_signature' };
  let event: unknown;
  try { event = JSON.parse(rawBody.toString('utf8')); } catch { return { kind: 'rejected', reason: 'malformed' }; }
  if (!record(event) || !squareId(event.event_id) || typeof event.type !== 'string' || !squareId(event.merchant_id)
      || typeof event.created_at !== 'string' || !record(event.data) || !record(event.data.object)) {
    return { kind: 'rejected', reason: 'malformed' };
  }
  const createdAt = new Date(event.created_at);
  if (!Number.isFinite(createdAt.getTime())) return { kind: 'rejected', reason: 'malformed' };
  if (createdAt.getTime() - now.getTime() > clockSkewMs) return { kind: 'rejected', reason: 'clock_skew' };

  const deliveryRef = sourceReference(config.referenceKey, 'square', 'delivery', event.event_id);
  const ignore = (reason: IgnoredReason): Extract<SquareSignal, { kind: 'ignored' }> => ({ kind: 'ignored', deliveryRef, reason });
  if (event.merchant_id !== config.merchantId) return ignore('merchant');
  const purchaseRef = (paymentId: string) => sourceReference(config.referenceKey, 'square', 'payment', config.merchantId, paymentId);

  if (event.type === 'payment.created' || event.type === 'payment.updated') {
    const payment = event.data.object.payment;
    if (!record(payment) || !squareId(payment.id) || typeof payment.status !== 'string') {
      return { kind: 'rejected', reason: 'malformed' };
    }
    // Receipt-ready: the payment completed and Square issued its receipt.
    if (payment.status !== 'COMPLETED' || typeof payment.receipt_number !== 'string') return ignore('not_completed');
    if (!squareId(payment.customer_id)) return ignore('no_customer');
    // A fresh payment.updated delivery may describe a purchase made long before enrollment.
    if (typeof payment.created_at !== 'string') return { kind: 'rejected', reason: 'malformed' };
    let paymentCreatedAt = new Date(payment.created_at);
    if (!Number.isFinite(paymentCreatedAt.getTime()) || paymentCreatedAt > createdAt) {
      return { kind: 'rejected', reason: 'malformed' };
    }
    if (payment.is_offline_payment === true || payment.offline_payment_details != null) {
      const details = payment.offline_payment_details;
      if (!record(details) || typeof details.client_created_at !== 'string') return ignore('unknown_payment_time');
      const deviceTime = new Date(details.client_created_at);
      if (!Number.isFinite(deviceTime.getTime()) || deviceTime > paymentCreatedAt) return ignore('unknown_payment_time');
      paymentCreatedAt = deviceTime;
    }
    if (now.getTime() - paymentCreatedAt.getTime() > config.lateAfterMs) return ignore('late');
    return {
      kind: 'purchase', deliveryRef, purchaseRef: purchaseRef(payment.id),
      subjectRef: squareSubjectRef(config, payment.customer_id), occurredAt: createdAt, paymentCreatedAt,
    };
  }
  if (event.type === 'refund.created' || event.type === 'refund.updated') {
    const refund = event.data.object.refund;
    if (!record(refund) || !squareId(refund.payment_id) || typeof refund.status !== 'string') {
      return { kind: 'rejected', reason: 'malformed' };
    }
    // A pending refund already withdraws a pending offer; failed or rejected refunds change nothing.
    if (refund.status !== 'PENDING' && refund.status !== 'COMPLETED') return ignore('refund_not_effective');
    return { kind: 'refund', deliveryRef, purchaseRef: purchaseRef(refund.payment_id), occurredAt: createdAt };
  }
  return ignore('event_type');
}
