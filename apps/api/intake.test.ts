import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { request } from 'node:http';
import test from 'node:test';
import { sql } from 'kysely';
import { migrate, openDatabase } from '../../packages/db/index.ts';
import { isDemoQuote, type DemoQuote } from '../../packages/contracts/demo.ts';
import { createDemoServer, seedDemo } from './dev.ts';

test('reviewed offer reaches PostgreSQL over HTTP and a retried approval credits exactly once', async () => {
  const connection = process.env.DATABASE_URL;
  assert.ok(connection, 'Set DATABASE_URL to a disposable PostgreSQL database.');
  const admin = openDatabase(connection);
  const schema = 'intake_test_' + randomUUID().replaceAll('-', '');
  const url = new URL(connection);
  url.searchParams.set('options', ((url.searchParams.get('options') ?? '') + ' -c search_path=' + schema).trim());
  const db = openDatabase(url.toString());
  try {
    await sql`create schema ${sql.id(schema)}`.execute(admin);
    await migrate(db);
    const server = createDemoServer(await seedDemo(db));
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    try {
      const address = server.address();
      assert.ok(address && typeof address === 'object');
      const port = address.port;
      function submit(offerId?: string): Promise<DemoQuote> {
        return new Promise((resolve, reject) => {
          const req = request({
            hostname: '127.0.0.1', port,
            path: offerId ? '/demo/current/decision' : '/demo/current', method: offerId ? 'POST' : 'GET',
            headers: offerId ? { 'Content-Type': 'application/json', 'If-Match': '"' + offerId + '"' } : {},
          }, res => {
            let body = '';
            res.setEncoding('utf8').on('data', chunk => { body += chunk; });
            res.once('end', () => {
              try {
                assert.equal(res.statusCode, 200);
                const quote: unknown = JSON.parse(body);
                assert.ok(isDemoQuote(quote));
                resolve(quote);
              } catch (error) { reject(error); }
            });
          });
          req.on('error', reject).end(offerId ? '{"decision":"accept"}' : undefined);
        });
      }
      const quote = await submit();
      assert.equal(quote.status, 'pending');
      const approvals = await Promise.all([submit(quote.offerId), submit(quote.offerId)]);
      assert.ok(approvals.every(receipt => receipt.status === 'accepted' && receipt.offerId === quote.offerId));
      assert.deepEqual(await db.selectFrom('reward_transfers').select('amount_cents').execute(), [{ amount_cents: quote.rewardCents }]);
      assert.deepEqual(await db.selectFrom('contributions').select('category').execute(), [{ category: 'groceries' }]);
      assert.deepEqual(await db.selectFrom('analytics_outbox').selectAll().execute(), []);
    } finally {
      await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
    }
  } finally {
    await db.destroy();
    try { await sql`drop schema if exists ${sql.id(schema)} cascade`.execute(admin); }
    finally { await admin.destroy(); }
  }
});
