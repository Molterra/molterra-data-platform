import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import pg from 'pg';

test('deployable projection SQL keeps durable tombstones, contiguous receipts and the original deadline', async () => {
  if (!process.env.DATABASE_URL) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database.');
  const client = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await client.connect();
  try {
    await client.query("SET TIME ZONE 'UTC'");
    await client.query(`CREATE TEMP TABLE pilot_events (
      studyId text, recordId text, attempt integer, operation text, retainUntil text, termsVersion text,
      purpose text, recipient text, purchase_category text)`);
    await client.query(`CREATE TEMP TABLE pilot_receipts (
      studyId text, recordId text, attempt integer, operation text, retainUntil text)`);
    const projection = await readFile(new URL('../../docs/foundry/synthetic-projection.sql', import.meta.url), 'utf8');
    async function send(recordId: string, attempt: number, op: 'upsert' | 'delete', deadline: string | null) {
      const values = ['synthetic-purchase-category-v1', recordId, attempt, op, deadline];
      await client.query('INSERT INTO pilot_receipts VALUES($1,$2,$3,$4,$5)', values);
      if (op === 'upsert') await client.query(`INSERT INTO pilot_events VALUES(
        $1,$2,$3,$4,$5,'purchase-category-v1','First-party purchase category research','Molterra','groceries')`, values);
    }
    async function observe(id: string) {
      const rows = (await client.query(projection)).rows.filter(row => row.recordid === id);
      assert.equal(rows.length, 1);
      const [{ lastattempt, lastdeleteattempt, deleted, purchasecategory }] = rows;
      return [lastattempt, lastdeleteattempt, deleted, purchasecategory];
    }
    const future = '2099-01-01T00:00:00.000Z';
    await client.query("INSERT INTO pilot_receipts VALUES('synthetic-purchase-category-v1', 'fixture', 1, 'upsert', $1)", [future]);
    assert.deepEqual(await observe('fixture'), [0, 0, false, null]);
    await send('fixture', 1, 'upsert', future);
    await send('fixture', 1, 'upsert', future);
    assert.deepEqual(await observe('fixture'), [1, 0, false, 'groceries']);
    await send('fixture', 3, 'delete', null);
    assert.deepEqual(await observe('fixture'), [0, 3, true, null]);
    await send('fixture', 2, 'upsert', future);
    assert.deepEqual(await observe('fixture'), [3, 3, true, null]);
    await client.query('TRUNCATE pilot_events');
    await send('fixture', 4, 'upsert', future);
    assert.deepEqual(await observe('fixture'), [4, 3, true, null]);
    // Cleanup can be verified without a raw payload, even if attempt 1 never arrived.
    await send('cleanup', 2, 'delete', null);
    await send('cleanup', 2, 'delete', null);
    assert.deepEqual(await observe('cleanup'), [0, 2, true, null]);
    await send('cleanup', 1, 'upsert', future);
    assert.deepEqual(await observe('cleanup'), [2, 2, true, null]);
    await send('expired', 1, 'upsert', '2000-01-01T00:00:00.000Z');
    await send('expired', 2, 'upsert', future);
    assert.deepEqual(await observe('expired'), [2, 0, true, null]);
  } finally {
    await client.end();
  }
});
