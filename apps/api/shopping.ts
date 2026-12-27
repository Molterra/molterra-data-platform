import { createHash } from 'node:crypto';
import { sql, type Kysely } from 'kysely';
import { pilotRewardCents } from '../../packages/contracts/demo.ts';
import { databaseRoles, issueOffer, lockParticipant, StoreError, type Database, type Offer } from '../../packages/db/index.ts';

/** The same build must include the transactional outbox writer and its migration.
 * The account-only service can still serve sign-in while the study is unavailable. */
export async function shoppingAvailable(db: Kysely<Database>): Promise<boolean> {
  if (!('foundrySync' in databaseRoles)) return false;
  const { rows: [row] } = await sql<{ ready: boolean }>`
    SELECT has_table_privilege(to_regclass('foundry_outbox'), 'INSERT')
      AND to_regprocedure('read_foundry_sync_payload(uuid)') IS NOT NULL AS ready`.execute(db);
  return row?.ready === true;
}

// Fixed UTC windows and bounded slots prevent repeated reviews from creating
// unlimited simulated credits. The opaque reference reveals no selected source.
const dailySlots = 6;
function reference(participant: string, day: number, slot: number): string {
  const bytes = createHash('sha256').update(`shopping-v1/${participant}/${day}/${slot}`).digest();
  bytes[6] = 0x80 | (bytes[6]! & 0x0f);
  bytes[8] = 0x80 | (bytes[8]! & 0x3f);
  const hex = bytes.subarray(0, 16).toString('hex');
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-');
}

/** Recover the same pending quote across devices. Only an explicit decision
 * through the usual /decision route can contribute a field or move money. */
export async function shoppingOffer(db: Kysely<Database>, participantId: string, testTime?: Date): Promise<Offer> {
  return db.transaction().execute(async tx => {
    await lockParticipant(tx, participantId, false);
    // The HTTP route never supplies a clock. Read database time after acquiring the lock.
    const now = testTime ?? (await tx.selectNoFrom(sql<Date>`clock_timestamp()`.as('now')).executeTakeFirstOrThrow()).now;
    const day = Math.floor(now.getTime() / 86_400_000);
    const slots = Array.from({ length: dailySlots }, (_, i) => reference(participantId, day, i));
    const closed = await tx.selectFrom('offers')
      .innerJoin('offer_decisions', 'offer_decisions.offer_id', 'offers.id')
      .select('source_event_id').where('participant_id', '=', participantId)
      .where('source_event_id', 'in', slots).execute();
    const sourceEventId = slots.find(id => !closed.some(row => row.source_event_id === id));
    if (!sourceEventId) throw new StoreError('expired', 'Daily study complete');
    return issueOffer(tx, {
      participantId, sourceEventId, expiresAt: new Date((day + 1) * 86_400_000), rewardCents: pilotRewardCents,
    });
  });
}
