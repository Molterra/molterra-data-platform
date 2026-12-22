import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, readdir, rm, stat } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test, type TestContext } from 'node:test';
import { sql } from 'kysely';
import { pilotRecoveryJournal, recoveryAttempt } from './recovery-journal.ts';
import { summarizeSyntheticPilot } from './summary.ts';
import { recoverPilotDeletion, runPilot, withPilotSchema } from './rehearsal.ts';
import type { PilotEvent } from './pilot.ts';

const url = process.env.DATABASE_URL;
if (!url) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database before running pilot tests.');
const databaseUrl: string = url;

async function testJournal(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'foundry-pending-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  return { directory, journal: pilotRecoveryJournal(directory) };
}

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

test('a failed hosted summary triggers a verified terminal delete without republishing an acknowledged category', async t => {
  const { journal } = await testJournal(t);
  const sent: [PilotEvent, number][] = [];
  const checked: number[] = [];
  await assert.rejects(withPilotSchema(databaseUrl, db => runPilot(db, {
    journal,
    async deliver(event, ordinal) { sent.push([event, ordinal]); },
    async checkpoint(_event, ordinal, expected) { checked.push(ordinal); return expected ? 1 : 0; },
    async logic() { throw new Error('synthetic AIP failure'); },
  })), /synthetic AIP failure/);
  assert.deepEqual(sent.map(([event, ordinal]) => [event.operation, ordinal]), [['upsert', 1], ['delete', recoveryAttempt]]);
  assert.deepEqual(checked, [1, recoveryAttempt]);
});

test('a missing first publish is cleaned up using only the terminal delete', async t => {
  const { journal } = await testJournal(t);
  const sent: [PilotEvent, number][] = [];
  await assert.rejects(withPilotSchema(databaseUrl, db => runPilot(db, {
    journal,
    async deliver(event, ordinal) {
      sent.push([event, ordinal]);
      if (ordinal === 1) throw new Error('publish status unknown');
    },
    async checkpoint(event, ordinal) {
      assert.equal(event.operation, 'delete');
      assert.equal(ordinal, recoveryAttempt);
      return 0;
    },
    async logic() { throw new Error('unexpected query'); },
  })), /publish status unknown/);
  assert.deepEqual(sent.map(([event, ordinal]) => [event.operation, ordinal]), [['upsert', 1], ['delete', recoveryAttempt]]);
  assert.deepEqual(Object.keys(sent[1][0]).sort(), ['operation', 'recordId', 'studyId']);
});

test('failed cleanup prints a retry command sufficient after the source schema is dropped', async t => {
  const { directory, journal } = await testJournal(t);
  const attempts: [PilotEvent, number][] = [];
  let acknowledge = false;
  const hosted = {
    journal,
    async deliver(event: PilotEvent, ordinal: number) {
      attempts.push([event, ordinal]);
      throw new Error('delivery reply lost');
    },
    async checkpoint(event: PilotEvent, ordinal: number, expected: 'groceries' | null): Promise<0> {
      assert.equal(event.operation, 'delete');
      assert.equal(ordinal, recoveryAttempt);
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
  assert.deepEqual(await readdir(directory), [`${recordId}.${ordinal}.pending`]);
  acknowledge = true;
  await recoverPilotDeletion(hosted, recordId, Number(ordinal), pilotRecoveryJournal(directory));
  assert.deepEqual(await readdir(directory), []);
  assert.deepEqual(attempts.slice(3), [cleanup, cleanup]);
});

test('a clean hosted rehearsal retains its marker through the stale replay, then retires it', async t => {
  const { directory, journal } = await testJournal(t);
  const result = await withPilotSchema(databaseUrl, db => runPilot(db, {
    journal,
    async deliver(event) {
      const entry = `${event.recordId}.${recoveryAttempt}.pending`;
      assert.deepEqual(await readdir(directory), [entry]);
      assert.equal((await stat(join(directory, entry))).size, 0);
    },
    async checkpoint(_event, _attempt, expected) { return expected ? 1 : 0; },
    async logic({ groceriesCount }) { return (await summarizeSyntheticPilot(groceriesCount, 'category_counts')).text; },
  }));
  assert.equal(result.counts.staleReplay, 0);
  assert.deepEqual(await readdir(directory), []);
});

test('journal reservations are exclusive for one key and independent across concurrent runs', async t => {
  const { directory, journal } = await testJournal(t);
  const first = '00000000-0000-4000-8000-000000000001';
  const second = '00000000-0000-4000-8000-000000000002';
  const results = await Promise.allSettled([journal.reserve(first), journal.reserve(first), journal.reserve(second)]);
  assert.equal(results.filter(result => result.status === 'fulfilled').length, 2);
  assert.equal((await readdir(directory)).length, 2);
  await journal.retire(first, recoveryAttempt);
  await journal.retire(first, recoveryAttempt);
  assert.deepEqual(await readdir(directory), [`${second}.${recoveryAttempt}.pending`]);
});

test('SIGKILL at the first publish leaves enough information for a fresh recovery after source teardown', async t => {
  const { directory } = await testJournal(t);
  let published = '';
  await withPilotSchema(databaseUrl, async db => {
    const { rows: [{ schema }] } = await sql<{ schema: string }>`SELECT current_schema() AS schema`.execute(db);
    const connection = new URL(databaseUrl);
    connection.searchParams.set('options', ((connection.searchParams.get('options') ?? '') + ' -c search_path=' + schema).trim());
    const child = spawn(process.execPath, ['--input-type=module', '-e', `
      import { writeSync } from 'node:fs';
      import { openDatabase } from ${JSON.stringify(new URL('../db/index.ts', import.meta.url).href)};
      import { runPilot } from ${JSON.stringify(new URL('./rehearsal.ts', import.meta.url).href)};
      import { pilotRecoveryJournal } from ${JSON.stringify(new URL('./recovery-journal.ts', import.meta.url).href)};
      await runPilot(openDatabase(process.env.DATABASE_URL), {
        journal: pilotRecoveryJournal(process.env.FOUNDRY_PILOT_STATE_DIR),
        async deliver(event) {
          writeSync(1, event.recordId);
          process.kill(process.pid, 'SIGKILL');
        },
      });
    `], { env: { ...process.env, DATABASE_URL: connection.toString(), FOUNDRY_PILOT_STATE_DIR: directory } });
    child.stdout.setEncoding('utf8').on('data', chunk => { published += chunk; });
    let stderr = '';
    child.stderr.setEncoding('utf8').on('data', chunk => { stderr += chunk; });
    const [status, signal] = await once(child, 'close');
    assert.equal(status, null, stderr);
    assert.equal(signal, 'SIGKILL');
  });
  const files = await readdir(directory);
  assert.deepEqual(files, [`${published}.${recoveryAttempt}.pending`]);
  const [recordId, ordinal] = files[0].split('.');
  await recoverPilotDeletion({
    async deliver(event, attempt) {
      assert.deepEqual(event, { operation: 'delete', studyId: 'synthetic-purchase-category-v1', recordId: published });
      assert.equal(attempt, recoveryAttempt);
    },
    async checkpoint() { return 0; },
  }, recordId, Number(ordinal), pilotRecoveryJournal(directory));
  assert.deepEqual(await readdir(directory), []);
});

test('a missing state directory prevents the first hosted request', async t => {
  const { directory } = await testJournal(t);
  let calls = 0;
  await assert.rejects(withPilotSchema(databaseUrl, db => runPilot(db, {
    journal: pilotRecoveryJournal(join(directory, 'missing')),
    async deliver() { calls++; },
    async checkpoint() { calls++; return 0; },
    async logic() { calls++; return ''; },
  })), { code: 'ENOENT' });
  assert.equal(calls, 0);
});
