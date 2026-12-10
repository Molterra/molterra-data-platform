import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { sql, type Kysely } from 'kysely';
import { decideOffer, eraseParticipant, migrate, openDatabase, type Database } from '../db/index.ts';
import { applyPilotEvent, createPilotOffer, createPilotTables, readPilotCounts, readPilotEvent, type PilotEvent } from './pilot.ts';
import { summarizeSyntheticPilot, type PilotLogic } from './summary.ts';

export interface HostedRehearsal {
  deliver: (event: PilotEvent, attempt: number) => Promise<void>;
  checkpoint: (event: PilotEvent, attempt: number, expected: 'groceries' | null) => Promise<0 | 1>;
  logic: PilotLogic;
}

// No caller-supplied schema or participant can enter the rehearsal.
export async function withPilotSchema<T>(connectionString: string, run: (db: Kysely<Database>) => Promise<T>): Promise<T> {
  const connection = new URL(connectionString);
  const schema = 'foundry_pilot_' + randomUUID().replaceAll('-', '');
  const admin = openDatabase(connectionString);
  try {
    await sql`CREATE SCHEMA ${sql.id(schema)}`.execute(admin);
    try {
      const options = connection.searchParams.get('options') ?? '';
      connection.searchParams.set('options', (options + ' -c search_path=' + schema).trim());
      const db = openDatabase(connection.toString());
      try {
        await migrate(db);
        await createPilotTables(db);
        return await run(db);
      } finally {
        await db.destroy();
      }
    } finally {
      await sql`DROP SCHEMA ${sql.id(schema)} CASCADE`.execute(admin);
    }
  } finally {
    await admin.destroy();
  }
}

export async function runPilot(db: Kysely<Database>, hosted?: HostedRehearsal) {
  const participantId = randomUUID();
  const { offer, recordId } = await createPilotOffer(db, participantId);
  const decision = { participantId, offerId: offer.id, decision: 'accept', category: 'groceries' } as const;
  assert.equal(await readPilotEvent(db, recordId), null, 'A pending offer produced a projection.');
  await decideOffer(db, decision);
  const accepted = await readPilotEvent(db, recordId);
  assert(accepted?.operation === 'upsert', 'The accepted fixture did not produce a category.');
  const tombstone = { studyId: accepted.studyId, recordId, operation: 'delete' } as const;
  let attempt = 0;
  let attemptedEvent: PilotEvent | undefined;
  let acknowledgedAttempt = 0;
  let verifiedDeleted = false;

  async function deliver(event: PilotEvent, expected: 'groceries' | null) {
    await applyPilotEvent(db, event);
    const counts = await readPilotCounts(db);
    assert.deepEqual(counts, expected ? [{ purchase_category: expected, count: 1 }] : [], 'Unexpected local projection.');
    const count = counts[0]?.count ?? 0;
    if (!hosted) return count;
    attemptedEvent = event;
    attempt++;
    await hosted.deliver(event, attempt);
    const observed = await hosted.checkpoint(event, attempt, expected);
    assert.equal(observed, count, 'The hosted and local projections disagree.');
    acknowledgedAttempt = attempt;
    verifiedDeleted = expected === null;
    return observed;
  }

  try {
    const first = await deliver(accepted, 'groceries');
    const summary = await summarizeSyntheticPilot(first, 'category_counts', hosted?.logic);
    await decideOffer(db, decision);
    const duplicate = await deliver(accepted, 'groceries');

    const erased = await eraseParticipant(db, participantId);
    assert.equal(erased.contributionsDeleted, 1, 'The source did not erase the fixture.');
    assert.equal(erased.ledgerOffersRetained, 1, 'The reward ledger did not retain exactly one offer.');
    assert.deepEqual(await readPilotEvent(db, recordId), tombstone, 'The source did not produce the terminal tombstone.');
    const deleted = await deliver(tombstone, null);
    // Deliberately deliver the ORIGINAL accepted payload, even though the source no longer has it.
    verifiedDeleted = false;
    const replay = await deliver(accepted, null);
    const afterReplay = await summarizeSyntheticPilot(replay, 'category_counts', hosted?.logic);
    const individual = await summarizeSyntheticPilot(replay, 'participant_history', hosted?.logic);
    assert.equal(individual.status, 'refused');
    return {
      projection: hosted ? 'foundry-development' : 'local-postgresql',
      summaryEngine: hosted ? 'hosted-aip-logic' : 'local-contract',
      counts: { accepted: first, duplicate, deleted, staleReplay: replay },
      rewardLedgerOffers: erased.ledgerOffersRetained,
      summaries: { accepted: summary, afterReplay, individual },
    };
  } catch (error) {
    // The network may fail after a publish commits. Re-send the identical ordinal before the terminal delete.
    if (hosted && attemptedEvent && !verifiedDeleted) {
      try {
        if (acknowledgedAttempt < attempt) {
          // Even if filling a receipt gap fails, send the delete. It takes effect across gaps.
          await hosted.deliver(attemptedEvent, attempt).catch(() => {});
        }
        await hosted.deliver(tombstone, attempt + 1);
        const remaining = await hosted.checkpoint(tombstone, attempt + 1, null);
        assert.equal(remaining, 0);
      } catch {
        throw new Error(`Hosted cleanup unverified for synthetic record ${recordId} after attempt ${attempt}. Inspect its receipt and finish deletion.`, { cause: error });
      }
    }
    throw error;
  }
}
