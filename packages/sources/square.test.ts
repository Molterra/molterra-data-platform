import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fixtureConfig as config, findSentinel, signFixture, squareFixture } from './fixtures/index.ts';
import { readSquareEvent, signSquareBody, squareConfigFromEnv, squareSubjectRef } from './square.ts';

const now = new Date('2026-11-30T15:00:05.000Z');

test('signature covers the registered URL and the exact body bytes', () => {
  const body = squareFixture('square-payment-completed');
  assert.equal(readSquareEvent(config, body, signFixture(body), now).kind, 'purchase');
  const rejected = (b: Buffer, signature: string | undefined) => assert.deepEqual(
    readSquareEvent(config, b, signature, now), { kind: 'rejected', reason: 'invalid_signature' });
  rejected(body, undefined);
  rejected(body, '');
  rejected(body, signFixture(body).replace(/^./, c => c === 'A' ? 'B' : 'A'));
  rejected(body, signSquareBody(config.signatureKey, 'https://other.molterra.test/hook', body));
  rejected(body, signSquareBody('wrong-key', config.notificationUrl, body));
  rejected(Buffer.from(body.toString().replace('4217', '4218')), signFixture(body));
  rejected(Buffer.concat([body, Buffer.from(' ')]), signFixture(body));
});

test('adapter emits only keyed references for a receipt-ready purchase of an enrolled shopper', () => {
  const body = squareFixture('square-payment-completed');
  const signal = readSquareEvent(config, body, signFixture(body), now);
  assert.equal(signal.kind, 'purchase');
  assert.ok(signal.kind === 'purchase');
  assert.deepEqual(Object.keys(signal).sort(), ['deliveryRef', 'kind', 'occurredAt', 'paymentCreatedAt', 'purchaseRef', 'subjectRef']);
  assert.equal(signal.subjectRef, squareSubjectRef(config, 'CUSTSANDBOXENROLLED'));
  assert.equal(signal.occurredAt.toISOString(), '2026-11-30T15:00:00.000Z');
  assert.equal(signal.paymentCreatedAt.toISOString(), '2026-11-30T14:59:58.000Z');
  const serialized = JSON.stringify(signal);
  assert.equal(findSentinel(serialized), undefined);
  // The same payment under a new delivery keeps its purchase reference; a different key changes every reference.
  const again = squareFixture('square-payment-completed', { eventId: 'another-delivery' });
  const replay = readSquareEvent(config, again, signFixture(again), now);
  assert.ok(replay.kind === 'purchase' && replay.purchaseRef === signal.purchaseRef && replay.deliveryRef !== signal.deliveryRef);
  const rekeyed = readSquareEvent({ ...config, referenceKey: 'another-reference-key-0123456789abcdef' }, body, signFixture(body), now);
  assert.ok(rekeyed.kind === 'purchase' && rekeyed.purchaseRef !== signal.purchaseRef && rekeyed.subjectRef !== signal.subjectRef);
});

test('ineligible and malformed signed events are discarded at the adapter', () => {
  const read = (body: Buffer, at = now) => readSquareEvent(config, body, signFixture(body), at);
  const reason = (body: Buffer, at = now) => {
    const signal = read(body, at);
    return signal.kind === 'ignored' || signal.kind === 'rejected' ? signal.kind + ':' + signal.reason : signal.kind;
  };
  assert.equal(reason(squareFixture('square-payment-approved')), 'ignored:not_completed');
  assert.equal(reason(squareFixture('square-payment-completed', { customerId: null })), 'ignored:no_customer');
  assert.equal(reason(squareFixture('square-payment-completed', { merchantId: 'OTHERMERCHANT' })), 'ignored:merchant');
  assert.equal(reason(squareFixture('square-payment-completed', { type: 'customer.created' })), 'ignored:event_type');
  const afterRefund = new Date('2026-11-30T16:00:01.000Z');
  assert.equal(reason(squareFixture('square-refund-failed'), afterRefund), 'ignored:refund_not_effective');
  assert.equal(reason(squareFixture('square-refund-completed'), afterRefund), 'refund');
  // Refunds withdraw offers whenever they arrive; lateness only stops new offers.
  assert.equal(reason(squareFixture('square-refund-completed'), new Date('2026-12-05T16:00:00.000Z')), 'refund');
  assert.equal(reason(squareFixture('square-payment-completed'), new Date('2026-12-01T15:00:01.000Z')), 'ignored:late');
  assert.equal(reason(squareFixture('square-payment-completed'), new Date('2026-11-30T14:54:59.000Z')), 'rejected:clock_skew');
  const stalePayment = { createdAt: now, paymentCreatedAt: new Date(now.getTime() - config.lateAfterMs - 1) };
  assert.equal(reason(squareFixture('square-payment-completed', stalePayment)), 'ignored:late');
  const inconsistent = { createdAt: now, paymentCreatedAt: new Date(now.getTime() + 1000) };
  assert.equal(reason(squareFixture('square-payment-completed', inconsistent)), 'rejected:malformed');
  const missingTime = JSON.parse(squareFixture('square-payment-completed').toString());
  delete missingTime.data.object.payment.created_at;
  assert.equal(reason(Buffer.from(JSON.stringify(missingTime))), 'rejected:malformed');
  assert.equal(reason(Buffer.from('{"event_id":')), 'rejected:malformed');
  assert.equal(reason(Buffer.from('[]')), 'rejected:malformed');
  assert.equal(reason(squareFixture('square-payment-completed', { eventId: 'bad id with spaces' })), 'rejected:malformed');
  const big = Buffer.alloc(64 * 1024 + 1, 0x20);
  assert.deepEqual(readSquareEvent(config, big, signFixture(big), now), { kind: 'rejected', reason: 'too_large' });
});

test('offline checkout uses the original device time and skips a sync with unknown timing', () => {
  const event = JSON.parse(squareFixture('square-payment-completed', { createdAt: now }).toString());
  const payment = event.data.object.payment;
  payment.is_offline_payment = true;
  const read = () => {
    const body = Buffer.from(JSON.stringify(event));
    return readSquareEvent(config, body, signFixture(body), now);
  };
  const missing = read();
  assert.ok(missing.kind === 'ignored' && missing.reason === 'unknown_payment_time');
  payment.offline_payment_details = { client_created_at: '2026-11-30T13:01:00Z' };
  const recent = read();
  assert.ok(recent.kind === 'purchase');
  assert.equal(recent.paymentCreatedAt.toISOString(), '2026-11-30T13:01:00.000Z');
  payment.offline_payment_details.client_created_at = '2026-11-28T13:01:00Z';
  const stale = read();
  assert.ok(stale.kind === 'ignored' && stale.reason === 'late');
});

test('configuration comes from the environment and requires an https notification URL and a long reference key', () => {
  const env = {
    SQUARE_WEBHOOK_SIGNATURE_KEY: 'k', SQUARE_WEBHOOK_URL: 'https://intake.molterra.test/sources/square/webhook',
    SQUARE_MERCHANT_ID: 'M', SOURCE_REFERENCE_KEY: 'x'.repeat(32),
  };
  assert.equal(squareConfigFromEnv(env).notificationUrl, env.SQUARE_WEBHOOK_URL);
  assert.throws(() => squareConfigFromEnv({ ...env, SQUARE_WEBHOOK_SIGNATURE_KEY: undefined }), /SQUARE_WEBHOOK_SIGNATURE_KEY/);
  assert.throws(() => squareConfigFromEnv({ ...env, SQUARE_WEBHOOK_URL: 'http://intake.molterra.test/hook' }), /https/);
  assert.throws(() => squareConfigFromEnv({ ...env, SOURCE_REFERENCE_KEY: 'short' }), /32/);
});
