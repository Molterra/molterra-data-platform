import { randomUUID } from 'node:crypto';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import { demoCategory, pilotRewardCents } from '../contracts/demo.ts';
import { issueOffer } from '../db/index.ts';
import type { Database, Offer } from '../db/index.ts';

type Db = Kysely<Database>;
export const pilotStudyId = 'synthetic-purchase-category-v1';
const termsVersion = 'purchase-category-v1';
const purpose = 'First-party purchase category research';
const recipient = 'Molterra';
const retentionDays = 30;

interface PilotKey {
  studyId: typeof pilotStudyId;
  recordId: string;
}

export type PilotEvent = PilotKey & (
  | { operation: 'delete' }
  | {
      operation: 'upsert';
      termsVersion: typeof termsVersion;
      purpose: typeof purpose;
      recipient: typeof recipient;
      retainUntil: string;
      purchase_category: typeof demoCategory;
    }
);

export function assertPilotEvent(value: unknown): asserts value is PilotEvent {
  if (!value || typeof value !== 'object') throw new Error('Expected a synthetic pilot event.');
  const event = value as Record<string, unknown>;
  const keys = ['operation', 'studyId', 'recordId'];
  if (event.studyId !== pilotStudyId || typeof event.recordId !== 'string'
      || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(event.recordId)) {
    throw new Error('Invalid synthetic study or record ID.');
  }
  if (event.operation === 'upsert') {
    keys.push('termsVersion', 'purpose', 'recipient', 'retainUntil', 'purchase_category');
    if (event.termsVersion !== termsVersion || event.purpose !== purpose || event.recipient !== recipient
        || event.purchase_category !== demoCategory || typeof event.retainUntil !== 'string'
        || !Number.isFinite(Date.parse(event.retainUntil))
        || new Date(event.retainUntil).toISOString() !== event.retainUntil) {
      throw new Error('Invalid synthetic grant terms, category or retention deadline.');
    }
  } else if (event.operation !== 'delete') {
    throw new Error('Unknown synthetic pilot operation.');
  }
  if (Object.keys(event).length !== keys.length || !keys.every(key => Object.hasOwn(event, key))) {
    throw new Error('Unexpected synthetic pilot fields.');
  }
}

/** The caller provisions a disposable schema with the ordinary consumer migrations. */
export async function createPilotTables(db: Db): Promise<void> {
  await db.transaction().execute(async tx => {
    await sql`
      CREATE TABLE IF NOT EXISTS foundry_pilot_grants (
        record_id uuid PRIMARY KEY,
        offer_id uuid UNIQUE REFERENCES offers(id) ON DELETE CASCADE
      )`.execute(tx);
    await sql`
      CREATE TABLE IF NOT EXISTS foundry_pilot_projection (
        record_id uuid PRIMARY KEY,
        purchase_category text,
        retain_until timestamptz,
        CHECK ((purchase_category IS NULL AND retain_until IS NULL)
           OR (purchase_category IS NOT NULL AND purchase_category = 'groceries' AND retain_until IS NOT NULL))
      )`.execute(tx);
  });
}

/** Only a newly issued fixture offer can acquire a projection key. */
export async function createPilotOffer(db: Db, participantId: string): Promise<{ offer: Offer; recordId: string }> {
  return db.transaction().execute(async tx => {
    const { expiresAt } = await tx.selectNoFrom(sql<Date>`statement_timestamp() + interval '1 hour'`.as('expiresAt'))
      .executeTakeFirstOrThrow();
    const offer = await issueOffer(tx, { participantId, sourceEventId: randomUUID(), rewardCents: pilotRewardCents, expiresAt });
    const recordId = randomUUID();
    await sql`INSERT INTO foundry_pilot_grants (record_id, offer_id) VALUES (${recordId}, ${offer.id})`.execute(tx);
    return { offer, recordId };
  });
}

/** Reconcile from the accepted decision and its audited, unexpired contribution on each read. */
export async function readPilotEvent(db: Db, recordId: string): Promise<PilotEvent | null> {
  return db.transaction().execute(async tx => {
    const { rows: [grant] } = await sql<{ record_id: string; offer_id: string | null }>`
      SELECT record_id, offer_id FROM foundry_pilot_grants WHERE record_id = ${recordId} FOR UPDATE`.execute(tx);
    if (!grant) return null;
    const tombstone: PilotEvent = { operation: 'delete', studyId: pilotStudyId, recordId: grant.record_id };
    if (!grant.offer_id) return tombstone;

    const accepted = await tx.selectFrom('offers')
      .innerJoin('offer_decisions', 'offer_decisions.offer_id', 'offers.id')
      .where('offers.id', '=', grant.offer_id).where('offer_decisions.decision', '=', 'accept')
      .where('offers.terms_version', '=', termsVersion).where('offers.purpose', '=', purpose)
      .where('offers.recipient', '=', recipient).where('offers.retention_days', '=', retentionDays)
      .where('offers.permitted_field', '=', 'purchase_category')
      .select('offers.participant_id').executeTakeFirst();
    if (!accepted) return null;

    const { rows: [field] } = await sql<{ category: string; delete_after: Date }>`
      SELECT category, delete_after FROM read_contributions('pilot_research', ${accepted.participant_id}::uuid)
      WHERE offer_id = ${grant.offer_id}`.execute(tx);
    if (!field) {
      // Accepted contributions cannot be recreated. Keep only the opaque key for future delete retries.
      await sql`UPDATE foundry_pilot_grants SET offer_id = NULL WHERE record_id = ${recordId}`.execute(tx);
      return tombstone;
    }
    if (field.category !== demoCategory) return null;
    return {
      operation: 'upsert', studyId: pilotStudyId, recordId: grant.record_id, termsVersion, purpose, recipient,
      purchase_category: demoCategory, retainUntil: field.delete_after.toISOString(),
    };
  });
}

/** Local durable receiver models the target's replay contract. A tombstone keeps just the grant-scoped key. */
export async function applyPilotEvent(db: Db, event: PilotEvent): Promise<void> {
  assertPilotEvent(event);
  if (event.operation === 'delete') {
    await sql`
      INSERT INTO foundry_pilot_projection (record_id) VALUES (${event.recordId})
      ON CONFLICT (record_id) DO UPDATE SET purchase_category = NULL, retain_until = NULL`.execute(db);
    return;
  }
  // No delivery can replace the immutable first value or an existing terminal marker.
  await sql`
    INSERT INTO foundry_pilot_projection AS current (record_id, purchase_category, retain_until)
    SELECT ${event.recordId}, CASE WHEN deadline > statement_timestamp() THEN ${event.purchase_category} END,
           CASE WHEN deadline > statement_timestamp() THEN deadline END
    FROM (SELECT ${event.retainUntil}::timestamptz AS deadline) AS incoming
    ON CONFLICT (record_id) DO UPDATE SET purchase_category = NULL, retain_until = NULL
    WHERE current.retain_until <= statement_timestamp()`.execute(db);
}

export async function readPilotCounts(db: Db): Promise<{ purchase_category: typeof demoCategory; count: number }[]> {
  return db.transaction().execute(async tx => {
    await sql`
      UPDATE foundry_pilot_projection SET purchase_category = NULL, retain_until = NULL
      WHERE retain_until <= statement_timestamp()`.execute(tx);
    const { rows } = await sql<{ purchase_category: typeof demoCategory; count: number }>`
      SELECT purchase_category, count(*)::integer AS count FROM foundry_pilot_projection
      WHERE retain_until > statement_timestamp() GROUP BY purchase_category`.execute(tx);
    return rows;
  });
}
