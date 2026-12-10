import assert from 'node:assert/strict';
import { test } from 'node:test';
import { recoverPilotDeletion, runPilot, withPilotSchema } from './rehearsal.ts';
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

test('a missing first publish is cleaned up using only the terminal delete', async () => {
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
  assert.deepEqual(sent.map(([event, ordinal]) => [event.operation, ordinal]), [['upsert', 1], ['delete', 2]]);
  assert.deepEqual(Object.keys(sent[1][0]).sort(), ['operation', 'recordId', 'studyId']);
});

test('failed cleanup prints a retry command sufficient after the source schema is dropped', async () => {
  const attempts: [PilotEvent, number][] = [];
  let acknowledge = false;
  const hosted = {
    async deliver(event: PilotEvent, ordinal: number) {
      attempts.push([event, ordinal]);
      throw new Error('delivery reply lost');
    },
    async checkpoint(event: PilotEvent, ordinal: number, expected: 'groceries' | null): Promise<0> {
      assert.equal(event.operation, 'delete');
      assert.equal(ordinal, 2);
      assert.equal(expected, null);
      if (!acknowledge) throw new Error('index unavailable');
      return 0;
    },
    async logic(): Promise<string> { throw new Error('unexpected query'); },
  };
  const result = await withPilotSchema(databaseUrl, db => runPilot(db, hosted)).catch((error: unknown) => error);
  assert.ok(result instanceof Error);
  const command = /npm run foundry:pilot -- --recover-delete ([0-9a-f-]{36}) ([0-9]+)$/.exec(result.message);
  const [original, cleanup, retry] = attempts;
  assert.equal(original[0].operation, 'upsert');
  assert.equal(cleanup[0].operation, 'delete');
  assert.deepEqual(retry, cleanup);
  assert.ok(command);
  const [, recordId, ordinal] = command;
  assert.equal(recordId, original[0].recordId);
  acknowledge = true;
  await recoverPilotDeletion(hosted, recordId, Number(ordinal));
  assert.deepEqual(attempts.slice(3), [cleanup, cleanup]);
});
