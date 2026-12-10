import assert from 'node:assert/strict';
import test from 'node:test';
import { createHostedPilot } from './hosted.ts';
import { pilotStudyId, type PilotEvent } from './pilot.ts';
import { molterraFoundryOrigin } from './hosted-origin.ts';

const env = {
  FOUNDRY_PILOT_TOKEN: 'unit-test-only',
  FOUNDRY_PILOT_STREAM_DATASET_RID: 'test-stream',
  FOUNDRY_PILOT_ONTOLOGY: 'test-ontology',
  FOUNDRY_PILOT_STATE_TYPE: 'TestState',
};
const key = { recordId: 'a9a83edc-e7b8-4f57-aad6-6de6249b916d', studyId: pilotStudyId } as const;
const upsert: PilotEvent = {
  ...key, operation: 'upsert', purpose: 'First-party purchase category research', recipient: 'Molterra',
  termsVersion: 'purchase-category-v1', retainUntil: '2027-01-01T00:00:00.000Z', purchase_category: 'groceries',
};
const tombstone: PilotEvent = { ...key, operation: 'delete' };

function row(lastAttempt: number, deleted: boolean, lastDeleteAttempt = deleted ? lastAttempt : 0) {
  return { ...key, __primaryKey: key.recordId, lastAttempt, lastDeleteAttempt, deleted, tombstoned: deleted, purchaseCategory: deleted ? null : 'groceries' };
}

test('publishes only validated synthetic events and the ordinal to the configured stream', async () => {
  const records: unknown[] = [];
  const hosted = createHostedPilot(env, async (url, init) => {
    assert.equal(String(url), molterraFoundryOrigin + '/api/v2/highScale/streams/datasets/test-stream/streams/master/publishRecord');
    assert.equal(init?.method, 'POST');
    assert.equal(init?.redirect, 'error');
    assert.equal(new Headers(init?.headers).get('Authorization'), 'Bearer unit-test-only');
    records.push(JSON.parse(String(init?.body)));
    return new Response(null, { status: 204 });
  });
  await hosted.deliver(upsert, 1);
  await hosted.deliver(tombstone, 2);
  await assert.rejects(hosted.deliver({ ...tombstone, extra: true } as PilotEvent, 3), /Unexpected/);
  await assert.rejects(hosted.deliver(upsert, 0), /attempt/);
  assert.deepEqual(records, [{ record: { ...upsert, attempt: 1 } }, { record: { ...tombstone, attempt: 2 } }]);
  assert.throws(() => createHostedPilot({ ...env, FOUNDRY_PILOT_ORIGIN: 'https://elsewhere.invalid' }));
});

test('reads the real active cardinality only after the exact delivery reached the same index', async () => {
  let attempt = 1;
  let deleted = false;
  let receiptReads = 0;
  let activeReads = 0;
  const hosted = createHostedPilot(env, async (url, init) => {
    assert.equal(String(url), molterraFoundryOrigin + '/api/v2/ontologies/test-ontology/objects/TestState/search');
    const payload = JSON.parse(String(init?.body));
    const recordFilter = { type: 'eq', field: 'recordId', value: key.recordId };
    if (payload.where.type === 'eq') {
      assert.deepEqual(payload.where, recordFilter);
      receiptReads++;
      const observed = (receiptReads === 1 && attempt === 4) ? 3 : attempt;
      return Response.json({ data: [row(observed, deleted)] });
    }
    assert.deepEqual(payload.where, { type: 'and', value: [recordFilter,
      { type: 'eq', field: 'purchaseCategory', value: 'groceries' }] });
    activeReads++;
    return Response.json({ data: deleted ? [] : [row(attempt, false)] });
  }, { timeoutMs: 500, intervalMs: 1 });

  assert.equal(await hosted.checkpoint(upsert, attempt, 'groceries'), 1);
  deleted = true;
  attempt = 4;
  receiptReads = 0;
  assert.equal(await hosted.checkpoint(upsert, attempt, null), 0);
  assert.equal(receiptReads, 2);
  assert.equal(activeReads, 2);
});

test('stale receipt, nonredacted tombstone, malformed page or failed search cannot prove deletion', async () => {
  const cases = [
    { answer: () => Response.json({ data: [row(3, true)] }), error: /timeout/ },
    { answer: () => Response.json({ data: [{ ...row(4, true), purchaseCategory: 'groceries' }] }), error: /wrong category/ },
    { answer: () => Response.json({ data: [{ ...row(4, true), tombstoned: false }] }), error: /wrong category/ },
    { answer: () => Response.json({ data: [row(4, false)] }), error: /wrong category/ },
    { answer: () => Response.json({ data: [], nextPageToken: 'more' }), error: /ambiguous/ },
    { answer: () => Response.json({}), error: /ambiguous/ },
    { answer: () => new Response(null, { status: 403 }), error: /403/ },
    { answer: () => new Response(null, { status: 404 }), error: /404/ },
  ];
  for (const { answer, error } of cases) {
    const hosted = createHostedPilot(env, async () => answer(), { timeoutMs: 25, intervalMs: 2 });
    await assert.rejects(hosted.checkpoint(upsert, 4, null), error);
  }
});

test('cleanup proves its own delete across a delivery gap and checks absence in the active index', async () => {
  let activeReads = 0;
  let receipt = row(0, true, 2);
  let active: ReturnType<typeof row>[] = [];
  const hosted = createHostedPilot(env, async (_url, init) => {
    const payload = JSON.parse(String(init?.body));
    if (payload.where.type === 'eq') return Response.json({ data: [receipt] });
    activeReads++;
    return Response.json({ data: active });
  }, { timeoutMs: 25, intervalMs: 2 });
  assert.equal(await hosted.checkpoint(tombstone, 2, null), 0);
  assert.equal(activeReads, 1);
  await assert.rejects(hosted.checkpoint(upsert, 3, null), /timeout/);
  receipt = row(0, true, 1);
  await assert.rejects(hosted.checkpoint(tombstone, 2, null), /timeout/);
  receipt = row(0, true, 3);
  await assert.rejects(hosted.checkpoint(tombstone, 2, null), /advanced/);
  receipt = { ...row(0, true, 2), purchaseCategory: 'groceries' };
  await assert.rejects(hosted.checkpoint(tombstone, 2, null), /wrong category/);
  receipt = row(0, true, 2);
  active = [row(1, false)];
  await assert.rejects(hosted.checkpoint(tombstone, 2, null), /timeout/);
});
