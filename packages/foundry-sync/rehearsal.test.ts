import assert from 'node:assert/strict';
import { test } from 'node:test';
import { runPilot, withPilotSchema } from './rehearsal.ts';
import type { PilotEvent } from './pilot.ts';

const url = process.env.DATABASE_URL;
if (!url) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database before running pilot tests.');
const databaseUrl: string = url;

test('one synthetic consent and reward survive duplicate processing, and an erased field stays out of the summary after replay', async () => {
  const run = await withPilotSchema(databaseUrl, db => runPilot(db));
  assert.equal(run.projection, 'local-postgresql');
  assert.equal(run.summaryEngine, 'local-contract');
  assert.deepEqual(run.counts, { accepted: 1, duplicate: 1, deleted: 0, staleReplay: 0 });
  assert.equal(run.rewardLedgerOffers, 1);
  assert.equal(run.summaries.accepted.status, 'summary');
  assert.equal(run.summaries.afterReplay.status, 'insufficient_data');
  assert.equal(run.summaries.individual.status, 'refused');
});

test('a failed hosted summary triggers a verified terminal delete without republishing an acknowledged category', async () => {
  const sent: [PilotEvent, number][] = [];
  const checked: number[] = [];
  await assert.rejects(withPilotSchema(databaseUrl, db => runPilot(db, {
    async deliver(event, ordinal) { sent.push([event, ordinal]); },
    async checkpoint(_event, ordinal, expected) { checked.push(ordinal); return expected ? 1 : 0; },
    async logic() { throw new Error('synthetic AIP failure'); },
  })), /synthetic AIP failure/);
  assert.deepEqual(sent.map(([event, ordinal]) => [event.operation, ordinal]), [['upsert', 1], ['delete', 2]]);
  assert.deepEqual(checked, [1, 2]);
});

test('an uncertain publish retries the original ordinal and still sends the terminal delete when the retry fails', async () => {
  const sent: [PilotEvent, number][] = [];
  await assert.rejects(withPilotSchema(databaseUrl, db => runPilot(db, {
    async deliver(event, ordinal) {
      sent.push([event, ordinal]);
      if (ordinal === 1) throw new Error('publish status unknown');
    },
    async checkpoint(event, ordinal) {
      assert.equal(event.operation, 'delete');
      assert.equal(ordinal, 2);
      return 0;
    },
    async logic() { throw new Error('unexpected query'); },
  })), /publish status unknown/);
  assert.deepEqual(sent.map(([event, ordinal]) => [event.operation, ordinal]), [['upsert', 1], ['upsert', 1], ['delete', 2]]);
  assert.deepEqual(sent[0], sent[1]);
});
