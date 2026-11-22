import assert from 'node:assert/strict';
import { once } from 'node:events';
import { request } from 'node:http';
import { test } from 'node:test';
import type { Offer } from '../../packages/db/index.ts';
import { createDemoServer, localDatabaseUrl } from './dev.ts';

test('dev database config requires an explicit local TCP host or absolute socket directory', () => {
  for (const value of ['postgres://localhost/db', 'postgresql://127.0.0.1:5432/db', 'postgresql://[::1]/db',
    'postgresql:///db?host=%2Fprivate%2Ftmp%2Fpg-socket&port=5432']) {
    assert.ok(localDatabaseUrl(value));
  }
  assert.equal(new URL(localDatabaseUrl('postgresql:///db?host=%5B%3A%3A1%5D')).searchParams.get('host'), '::1');
  for (const value of [undefined, '', 'postgres:///db', 'https://127.0.0.1/db', 'postgres://example.test/db',
    'postgres://127.0.0.1/db?host=remote.test', 'postgres://remote.test/db?host=127.0.0.1',
    'postgres:///db?host=//remote.test/sock', 'postgres:///db?host=/tmp&host=remote.test',
    'postgres://localhost/db?options=extra', 'postgres://localhost/db?port=65536']) {
    assert.throws(() => localDatabaseUrl(value));
  }
});

test('local HTTP routes send scoped terms and accept only the native demo decision', async () => {
  const fixed: Offer = {
    id: 'synthetic-offer', analyticsId: 'private-analytics', participantId: 'private-participant',
    status: 'pending', currency: 'USD', rewardCents: 25, expiresAt: new Date(Date.now() + 60_000),
    terms: { version: 'purchase-category-v1', recipient: 'Molterra', purpose: 'First-party research',
      fields: ['purchase_category'], retentionDays: 30 },
  };
  const decisions: string[] = [];
  const server = createDemoServer({
    current: async () => fixed,
    decide: async decision => { decisions.push(decision); return { ...fixed, status: decision === 'accept' ? 'accepted' : 'declined' }; },
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    const address = server.address();
    assert.ok(address && typeof address === 'object');
    const req = (method: string, path: string, headers: Record<string, string> = {}, body = '') =>
      new Promise<{ status: number | undefined; body: string }>((resolve, reject) => {
        const client = request({ hostname: '127.0.0.1', port: address.port, method, path, headers }, res => {
          let content = '';
          res.setEncoding('utf8').on('data', chunk => { content += chunk; });
          res.on('end', () => resolve({ status: res.statusCode, body: content }));
        });
        client.on('error', reject);
        client.end(body);
      });
    const get = await req('GET', '/demo/current');
    assert.equal(get.status, 200);
    assert.equal(JSON.parse(get.body).terms.recipient, 'Molterra');
    assert.deepEqual(Object.keys(JSON.parse(get.body)).sort(), ['currency', 'expiresAt', 'offerId', 'rewardCents', 'status', 'terms']);
    assert.ok(!get.body.includes('private-'));
    assert.equal((await req('GET', '/demo/current', { Host: 'example.test' })).status, 403);
    assert.equal((await req('GET', '/demo/current', { Origin: 'null' })).status, 403);
    assert.equal((await req('GET', '/demo/current', { 'Sec-Fetch-Site': 'cross-site' })).status, 403);
    const post = (body: string) => req('POST', '/demo/current/decision', { 'Content-Type': 'application/json' }, body);
    assert.equal((await post('{"decision":"accept","category":"dining"}')).status, 400);
    assert.equal((await post('{"decision":"decline","decision":"accept"}')).status, 400);
    assert.equal((await post('{"decision":"unknown"}')).status, 400);
    assert.equal((await post(' '.repeat(300) + '{"decision":"accept"}')).status, 400);
    assert.equal((await req('POST', '/demo/current/decision', {}, '{"decision":"accept"}')).status, 415);
    const accept = '{"decision":"accept"}';
    assert.equal((await post(accept)).status, 428);
    const decideOffer = (id: string) => req('POST', '/demo/current/decision', { 'Content-Type': 'application/json', 'If-Match': '"' + id + '"' }, accept);
    assert.equal((await decideOffer('a-stale-offer')).status, 412);
    const accepted = await decideOffer(JSON.parse(get.body).offerId);
    assert.equal(accepted.status, 200);
    assert.equal(JSON.parse(accepted.body).status, 'accepted');
    assert.deepEqual(decisions, ['accept']);
  } finally {
    await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  }
});
