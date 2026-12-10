import assert from 'node:assert/strict';
import { once } from 'node:events';
import { mkdtemp, rename, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import type { Server } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fixtureConfig, findSentinel, signFixture, squareFixture } from '../../packages/sources/fixtures/index.ts';
import { relayPath, relaySignatureHeader, relayTimestampHeader } from '../../packages/sources/relay.ts';
import { readSquareEvent, squareSignatureHeader } from '../../packages/sources/square.ts';
import { createMerchantServer, eligibilityFromFile, squareWebhookPath } from './square.ts';

const now = new Date('2026-11-30T16:00:05.000Z');
const purchase = squareFixture('square-payment-completed');
const eligiblePurchase = readSquareEvent(fixtureConfig, purchase, signFixture(purchase), now);
assert.ok(eligiblePurchase.kind === 'purchase');
const { purchaseRef, subjectRef } = eligiblePurchase;
const baseOptions = {
  square: fixtureConfig, relayKey: 'a-test-relay-signing-key-0123456789', now: () => now,
  eligibleSubjectForPurchase: (ref: string) => ref === purchaseRef ? subjectRef : undefined,
};

async function listen(server: Server) {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address === 'object');
  return 'http://127.0.0.1:' + address.port;
}

async function deliver(base: string, body: Buffer) {
  const res = await fetch(base + squareWebhookPath, {
    method: 'POST', headers: { [squareSignatureHeader]: signFixture(body) }, body: new Uint8Array(body),
  });
  return { status: res.status, body: await res.json() };
}

test('checkout eligibility reloads on atomic replacement and fails closed for invalid or ambiguous records', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'merchant-eligibility-'));
  t.after(() => rm(dir, { recursive: true }));
  const path = join(dir, 'eligible.json');
  const lookup = eligibilityFromFile(path);
  const entry = { purchaseRef, subjectRef };
  const snapshot = (purchases: unknown[], completeThrough = now.toISOString()) => JSON.stringify({ completeThrough, purchases });
  const behind = new Date(now.getTime() - 60_000).toISOString();
  await writeFile(path, snapshot([], behind));
  await assert.rejects(async () => lookup(purchaseRef, now), /not covered/);
  await writeFile(path, snapshot([entry], behind));
  assert.equal(await lookup(purchaseRef, now), subjectRef);
  await writeFile(path + '.new', snapshot([]));
  await rename(path + '.new', path);
  assert.equal(await lookup(purchaseRef, now), undefined);
  for (const invalid of [snapshot([entry, entry]), snapshot([{ ...entry, customerId: 'raw' }]), snapshot([{ ...entry, subjectRef: 'raw' }]), snapshot([], 'Jan 1'), '{}']) {
    await writeFile(path, invalid);
    await assert.rejects(async () => lookup(purchaseRef, now), /Invalid merchant eligibility/);
  }
});

test('the merchant sends only matching opaque references and never forwards ignored purchases or unrelated refunds', async t => {
  const messages: { path?: string; body: string; signature: unknown; timestamp: unknown }[] = [];
  const upstream = createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    messages.push({ path: req.url, body: Buffer.concat(chunks).toString(), signature: req.headers[relaySignatureHeader], timestamp: req.headers[relayTimestampHeader] });
    res.end(JSON.stringify({ outcome: 'duplicate', reason: 'delivery', internal: 'upstream-only-field' }));
  });
  const relayUrl = await listen(upstream) + relayPath;
  t.after(() => new Promise<void>(resolve => upstream.close(() => resolve())));
  const eligibleEventTimes: string[] = [];
  const merchant = createMerchantServer({ ...baseOptions, relayUrl, eligibleSubjectForPurchase: (ref, eventTime) => {
    if (ref === purchaseRef) eligibleEventTimes.push(eventTime.toISOString());
    return baseOptions.eligibleSubjectForPurchase(ref);
  } });
  const base = await listen(merchant);
  t.after(() => new Promise<void>(resolve => merchant.close(() => resolve())));

  const unknownPurchase = squareFixture('square-payment-completed', { paymentId: 'OTHER' });
  const wrongCustomer = squareFixture('square-payment-completed', { customerId: 'DIFFERENT' });
  const unknownRefund = squareFixture('square-refund-completed', { paymentId: 'OTHER' });
  for (const body of [unknownPurchase, wrongCustomer, unknownRefund]) {
    assert.deepEqual(await deliver(base, body), { status: 200, body: { outcome: 'ignored', reason: 'unlinked' } });
  }
  assert.deepEqual(await deliver(base, squareFixture('square-payment-approved')), { status: 200, body: { outcome: 'ignored', reason: 'not_completed' } });
  assert.equal(messages.length, 0);
  for (const body of [squareFixture('square-refund-completed'), purchase]) {
    assert.deepEqual(await deliver(base, body), { status: 200, body: { outcome: 'duplicate', reason: 'delivery' } });
  }
  assert.equal(messages.length, 2);
  assert.deepEqual(eligibleEventTimes.slice(-2), ['2026-11-30T16:00:00.000Z', '2026-11-30T15:00:00.000Z']);
  assert.deepEqual(Object.keys(JSON.parse(messages[0]!.body)).sort(), ['deliveryRef', 'kind', 'purchaseRef']);
  for (const message of messages) {
    assert.equal(message.path, relayPath);
    assert.ok(message.signature && message.timestamp);
    assert.equal(findSentinel(message.body), undefined);
    assert.ok(message.body.includes(purchaseRef));
  }
});

test('unexpected relay destinations, redirects, responses and corrupt registry fail closed', async t => {
  for (const url of ['http://merchant.example' + relayPath, 'http://127.0.0.1/wrong', 'https://user:secret@merchant.example' + relayPath]) {
    assert.throws(() => createMerchantServer({ ...baseOptions, relayUrl: url }), /SOURCE_RELAY_URL/);
  }
  const paths: string[] = [];
  let status = 307;
  const upstream = createServer((req, res) => {
    paths.push(req.url!);
    res.writeHead(status, { Location: '/other' }).end(JSON.stringify({ outcome: 'ignored', reason: 'private_text' }));
  });
  const relayUrl = await listen(upstream) + relayPath;
  t.after(() => new Promise<void>(resolve => upstream.close(() => resolve())));
  let failLookup = false;
  const merchant = createMerchantServer({ ...baseOptions, relayUrl, eligibleSubjectForPurchase: () => {
    if (failLookup) throw new Error('merchant-private issue');
    return subjectRef;
  } });
  const base = await listen(merchant);
  t.after(() => new Promise<void>(resolve => merchant.close(() => resolve())));
  const retry = { status: 503, body: { error: 'service_unavailable' } };
  assert.deepEqual(await deliver(base, purchase), retry);
  status = 200;
  assert.deepEqual(await deliver(base, purchase), retry);
  failLookup = true;
  assert.deepEqual(await deliver(base, purchase), retry);
  assert.deepEqual(paths, [relayPath, relayPath]);
});
