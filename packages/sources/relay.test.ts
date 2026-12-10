import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { test } from 'node:test';
import { fixtureConfig, findSentinel, signFixture, squareFixture } from './fixtures/index.ts';
import { decodeRelay, encodeRelay, relayKeyFromEnv, relayMaxBytes, relayPath } from './relay.ts';
import { readSquareEvent } from './square.ts';

const now = new Date('2026-11-30T16:00:05.000Z');
const key = 'dedicated-fixture-only-merchant-relay-key';
const stamp = String(now.getTime());

function fixture(kind: 'purchase' | 'refund') {
  const raw = squareFixture(kind === 'purchase' ? 'square-payment-completed' : 'square-refund-completed');
  const parsed = readSquareEvent(fixtureConfig, raw, signFixture(raw), now);
  assert.ok(parsed.kind === 'purchase' || parsed.kind === 'refund');
  return parsed;
}

function readSigned(body: string, received = now) {
  const signature = createHmac('sha256', key).update('POST ' + relayPath + '\n' + stamp + '\n' + body).digest('hex');
  return decodeRelay(Buffer.from(body), stamp, signature, key, received);
}

test('both relay envelopes contain only the agreed references and timing fields', () => {
  for (const kind of ['purchase', 'refund'] as const) {
    const signal = { ...fixture(kind), internal: 'do not forward' };
    const encoded = encodeRelay(signal, key, now);
    assert.ok(Buffer.byteLength(encoded.body) <= relayMaxBytes);
    assert.equal(findSentinel(encoded.body), undefined);
    assert.ok(!encoded.body.includes('internal'));
    assert.deepEqual(Object.keys(JSON.parse(encoded.body)), kind === 'purchase'
      ? ['kind', 'deliveryRef', 'purchaseRef', 'subjectRef', 'occurredAt', 'paymentCreatedAt']
      : ['kind', 'deliveryRef', 'purchaseRef']);
    assert.equal(decodeRelay(Buffer.from(encoded.body), encoded.timestamp, encoded.signature, key, now).kind, kind);
  }
});

test('wrong keys, altered bytes, stale and future relay signatures cannot authorize a delivery', () => {
  const { body, signature } = encodeRelay(fixture('purchase'), key, now);
  const rejected = { kind: 'rejected', reason: 'invalid_signature' };
  assert.deepEqual(decodeRelay(Buffer.from(body), stamp, signature, key + 'wrong', now), rejected);
  assert.deepEqual(decodeRelay(Buffer.from(body + ' '), stamp, signature, key, now), rejected);
  assert.deepEqual(readSigned(body, new Date(now.getTime() + 301_000)), rejected);
  assert.deepEqual(readSigned(body, new Date(now.getTime() - 301_000)), rejected);
  assert.throws(() => relayKeyFromEnv({ SOURCE_RELAY_KEY: 'short' }));
});

test('signed unknown or duplicate fields, unkeyed identifiers and invalid dates fail closed', () => {
  const { body } = encodeRelay(fixture('purchase'), key, now);
  const purchase = JSON.parse(body);
  for (const bad of [
    JSON.stringify({ ...purchase, merchantName: 'example' }),
    body.replace('"kind":"purchase"', '"kind":"refund","kind":"purchase"'),
    JSON.stringify({ ...purchase, purchaseRef: 'plain-provider-id' }),
    JSON.stringify({ ...purchase, paymentCreatedAt: 'unknown' }),
    JSON.stringify({ ...purchase, kind: 'sleep' }),
  ]) assert.deepEqual(readSigned(bad), { kind: 'rejected', reason: 'malformed' });
  const stale = { ...purchase, paymentCreatedAt: new Date(now.getTime() - 86_400_001).toISOString() };
  assert.deepEqual(readSigned(JSON.stringify(stale)), { kind: 'rejected', reason: 'late' });
});
