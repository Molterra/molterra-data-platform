import { readFileSync } from 'node:fs';
import { signSquareBody, type SquareConfig } from '../square.ts';

/** Test-only signing material. Fixtures are synthetic; their sentinel values must never reach the database. */
export const fixtureConfig: SquareConfig = {
  signatureKey: 'fixture-signature-key-not-a-secret',
  notificationUrl: 'https://intake.molterra.test/sources/square/webhook',
  merchantId: 'MLSANDBOXMERCHANT',
  referenceKey: 'fixture-reference-key-0123456789abcdef',
  lateAfterMs: 24 * 3_600_000,
};

export const fixtureSentinels = [
  'MLSANDBOXMERCHANT', 'PAYSANDBOXRECEIPT01', 'CUSTSANDBOXENROLLED', 'CUSTSANDBOXOTHER', 'LSANDBOXLOCATION',
  'ORDERSANDBOX01', 'REFSANDBOX01', 'Corner Grocer Sentinel', 'Returned groceries', 'squareupsandbox.com',
];

/** The fixture amount, matched only as a JSON value: as a bare substring it also occurs in random UUIDs. */
const amountValue = /[:[,]"?4217"?[,\]}]/;

/** The first fixture sentinel found in serialized output, if any. */
export function findSentinel(serialized: string): string | undefined {
  return fixtureSentinels.find(sentinel => serialized.includes(sentinel)) ?? (amountValue.test(serialized) ? '4217' : undefined);
}

type Fixture = 'square-payment-completed' | 'square-payment-approved' | 'square-refund-completed' | 'square-refund-failed';

export interface FixtureChange {
  eventId?: string;
  createdAt?: Date;
  paymentCreatedAt?: Date;
  type?: string;
  merchantId?: string;
  paymentId?: string;
  customerId?: string | null;
}

export function squareFixture(name: Fixture, change: FixtureChange = {}): Buffer {
  const event = JSON.parse(readFileSync(new URL(name + '.json', import.meta.url), 'utf8'));
  if (change.eventId) event.event_id = change.eventId;
  if (change.createdAt) event.created_at = change.createdAt.toISOString();
  if (change.type) event.type = change.type;
  if (change.merchantId) event.merchant_id = change.merchantId;
  const { payment, refund } = event.data.object;
  const paymentCreatedAt = change.paymentCreatedAt ?? change.createdAt;
  if (payment && paymentCreatedAt) payment.created_at = paymentCreatedAt.toISOString();
  if (change.paymentId) {
    if (payment) payment.id = event.data.id = change.paymentId;
    if (refund) refund.payment_id = change.paymentId;
  }
  if (change.customerId !== undefined && payment) {
    if (change.customerId === null) delete payment.customer_id;
    else payment.customer_id = change.customerId;
  }
  return Buffer.from(JSON.stringify(event));
}

export function signFixture(body: Buffer, config: SquareConfig = fixtureConfig): string {
  return signSquareBody(config.signatureKey, config.notificationUrl, body);
}
