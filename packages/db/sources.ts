import { randomUUID } from 'node:crypto';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import { issueOffer, lockParticipant, StoreError } from './index.ts';
import type { Database, Tx } from './index.ts';

type Db = Kysely<Database>;
type Source = 'square';
type Outcome = Database['source_health_counts']['outcome'];

/** Store-side result of one verified delivery. Reasons are a closed set of short codes. */
export type IntakeResult =
  | { outcome: 'accepted'; reason: 'offer_created'; offerId: string }
  | { outcome: 'accepted'; reason: 'offer_withdrawn'; offerId: string }
  | { outcome: 'duplicate'; reason: 'delivery' | 'purchase' | 'refund' }
  | { outcome: 'ignored'; reason: string };

export interface PurchaseSignal {
  source: Source;
  deliveryRef: string;
  purchaseRef: string;
  subjectRef: string;
  occurredAt: Date;
  rewardCents: number;
  offerTtlMs: number;
}

export interface RefundSignal {
  source: Source;
  deliveryRef: string;
  purchaseRef: string;
}

const uuidFormat = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const reasonFormat = /^[a-z_]{1,32}$/;

function ref(value: string): string {
  if (typeof value !== 'string' || !uuidFormat.test(value)) throw new StoreError('invalid_input', 'Expected a source reference');
  return value;
}

async function count(db: Db | Tx, source: Source, outcome: Outcome, reason: string): Promise<void> {
  if (!reasonFormat.test(reason)) throw new StoreError('invalid_input', 'Unexpected health reason');
  await db.insertInto('source_health_counts')
    .values({ source, outcome, reason, count: '1', last_at: sql<Date>`clock_timestamp()` })
    .onConflict(conflict => conflict.columns(['source', 'outcome', 'reason']).doUpdateSet({
      count: sql<string>`source_health_counts.count + 1`, last_at: sql<Date>`clock_timestamp()`,
    })).execute();
}

/** Rejected and adapter-ignored deliveries leave only a counter (and the delivery digest, for duplicates). */
export async function recordRejected(db: Db, source: Source, reason: string): Promise<void> {
  await count(db, source, 'rejected', reason);
}

async function firstDelivery(tx: Tx, source: Source, deliveryRef: string): Promise<boolean> {
  const row = await tx.insertInto('source_deliveries').values({ source, delivery_ref: ref(deliveryRef) })
    .onConflict(conflict => conflict.columns(['source', 'delivery_ref']).doNothing())
    .returning('delivery_ref').executeTakeFirst();
  return !!row;
}

async function finish(tx: Tx, source: Source, result: IntakeResult): Promise<IntakeResult> {
  await count(tx, source, result.outcome, result.reason);
  return result;
}

export async function recordIgnored(db: Db, source: Source, deliveryRef: string, reason: string): Promise<IntakeResult> {
  return db.transaction().execute(async tx => {
    if (!await firstDelivery(tx, source, deliveryRef)) return finish(tx, source, { outcome: 'duplicate', reason: 'delivery' });
    return finish(tx, source, { outcome: 'ignored', reason });
  });
}

export async function recordPurchase(db: Db, signal: PurchaseSignal): Promise<IntakeResult> {
  const { source } = signal;
  const purchaseRef = ref(signal.purchaseRef);
  const subjectRef = ref(signal.subjectRef);
  return db.transaction().execute(async tx => {
    if (!await firstDelivery(tx, source, signal.deliveryRef)) return finish(tx, source, { outcome: 'duplicate', reason: 'delivery' });
    const link = await tx.selectFrom('source_links').select(['id', 'participant_id'])
      .where('source', '=', source).where('subject_ref', '=', subjectRef).where('unlinked_at', 'is', null)
      .executeTakeFirst();
    // Unlinked shoppers leave no purchase row: only the delivery digest and a counter.
    if (!link) return finish(tx, source, { outcome: 'ignored', reason: 'unlinked' });

    // Order checkout delivery with disconnect. Recheck the exact enrollment
    // after waiting for the participant lock, including a disconnect/reconnect.
    await lockParticipant(tx, link.participant_id, false);
    const active = await tx.selectFrom('source_links').select('id').where('id', '=', link.id)
      .where('unlinked_at', 'is', null)
      .where(sql<boolean>`date_trunc('milliseconds', linked_at) <= ${signal.occurredAt}`).executeTakeFirst();
    if (!active) return finish(tx, source, { outcome: 'ignored', reason: 'unlinked' });

    // The purchase row serializes repeated payment updates and a racing refund on its key.
    const claimed = await tx.insertInto('source_purchases')
      .values({ source, purchase_ref: purchaseRef, source_occurred_at: signal.occurredAt })
      .onConflict(conflict => conflict.columns(['source', 'purchase_ref']).doNothing())
      .returning('purchase_ref').executeTakeFirst();
    if (!claimed) {
      const prior = await tx.selectFrom('source_purchases').select(['offer_id', 'refunded_at'])
        .where('source', '=', source).where('purchase_ref', '=', purchaseRef).executeTakeFirstOrThrow();
      if (prior.offer_id) return finish(tx, source, { outcome: 'duplicate', reason: 'purchase' });
      return finish(tx, source, { outcome: 'ignored', reason: prior.refunded_at ? 'refunded' : 'purchase_unoffered' });
    }
    const receivedAt = (await tx.selectNoFrom(sql<Date>`clock_timestamp()`.as('at')).executeTakeFirstOrThrow()).at;
    const offer = await issueOffer(tx, {
      participantId: link.participant_id, sourceEventId: purchaseRef, rewardCents: signal.rewardCents,
      expiresAt: new Date(receivedAt.getTime() + signal.offerTtlMs),
    });
    await tx.updateTable('source_purchases').set({ offer_id: offer.id, offered_at: sql<Date>`clock_timestamp()` })
      .where('source', '=', source).where('purchase_ref', '=', purchaseRef).execute();
    await sql`UPDATE checkout_alerts SET pending = ${offer.id}, attempts = 0, next_at = clock_timestamp()
      WHERE link_id = ${link.id} AND expires_at > clock_timestamp()`.execute(tx);
    return finish(tx, source, { outcome: 'accepted', reason: 'offer_created', offerId: offer.id });
  });
}

/**
 * A refund withdraws an undecided, unexpired offer; an expired offer stays expired. After a decision the contribution and its
 * single credit stand; the ledger is never reversed or credited twice by a refund.
 */
export async function recordRefund(db: Db, signal: RefundSignal): Promise<IntakeResult> {
  const { source } = signal;
  const purchaseRef = ref(signal.purchaseRef);
  return db.transaction().execute(async tx => {
    if (!await firstDelivery(tx, source, signal.deliveryRef)) return finish(tx, source, { outcome: 'duplicate', reason: 'delivery' });
    const purchase = await tx.selectFrom('source_purchases').select(['offer_id', 'refunded_at'])
      .where('source', '=', source).where('purchase_ref', '=', purchaseRef).forUpdate().executeTakeFirst();
    if (purchase?.refunded_at) return finish(tx, source, { outcome: 'duplicate', reason: 'refund' });
    if (!purchase) {
      // Refund before the payment signal: a tombstone keeps a late purchase from producing an offer.
      await tx.insertInto('source_purchases')
        .values({ source, purchase_ref: purchaseRef, refunded_at: sql<Date>`clock_timestamp()` }).execute();
      return finish(tx, source, { outcome: 'ignored', reason: 'refund_without_offer' });
    }
    await tx.updateTable('source_purchases').set({ refunded_at: sql<Date>`clock_timestamp()` })
      .where('source', '=', source).where('purchase_ref', '=', purchaseRef).execute();
    if (!purchase.offer_id) return finish(tx, source, { outcome: 'ignored', reason: 'refund_without_offer' });

    // The participant lock serializes this with a decision on the same offer.
    const owner = await tx.selectFrom('offers').select('participant_id').where('id', '=', purchase.offer_id).executeTakeFirstOrThrow();
    await lockParticipant(tx, owner.participant_id, false);
    const { expired } = await tx.selectFrom('offers')
      .select(eb => eb('expires_at', '<=', sql<Date>`statement_timestamp()`).as('expired'))
      .where('id', '=', purchase.offer_id).executeTakeFirstOrThrow();
    const decided = await tx.selectFrom('offer_decisions').select('decision')
      .where('offer_id', '=', purchase.offer_id).executeTakeFirst();
    if (decided) return finish(tx, source, { outcome: 'ignored', reason: 'refund_after_decision' });
    if (expired) return finish(tx, source, { outcome: 'ignored', reason: 'refund_after_expiry' });
    await tx.insertInto('offer_withdrawals').values({ offer_id: purchase.offer_id, reason: 'purchase_refunded' }).execute();
    return finish(tx, source, { outcome: 'accepted', reason: 'offer_withdrawn', offerId: purchase.offer_id });
  });
}

interface Enrollment {
  participantId: string;
  source: Source;
  subjectRef: string;
}

interface Pass {
  deliveryRef: string;
  issuedAt: Date;
  expiresAt: Date;
}

/** Only the trusted adapter can supply an enrollment. A consumed pass and its
 * link commit together. Delivery digests outlive the five-minute replay window. */
export async function linkSource(db: Db, input: Enrollment, pass?: Pass): Promise<string> {
  const subjectRef = ref(input.subjectRef);
  const participantId = ref(input.participantId);
  return db.transaction().execute(async tx => {
    await lockParticipant(tx, participantId, !pass);
    if (pass) {
      const latest = await tx.selectFrom('source_links').select(['subject_ref', 'unlinked_at'])
        .where('source', '=', input.source).where('participant_id', '=', participantId)
        .orderBy('linked_at', 'desc').limit(1).executeTakeFirst();
      const { now } = await tx.selectNoFrom(sql<Date>`clock_timestamp()`.as('now')).executeTakeFirstOrThrow();
      if (pass.expiresAt <= now || (latest?.unlinked_at && latest.unlinked_at >= pass.issuedAt)) {
        throw new StoreError('expired', 'Request a fresh pass');
      }
      if (latest && !latest.unlinked_at && latest.subject_ref !== subjectRef) {
        throw new StoreError('conflict', 'Disconnect the existing checkout first');
      }
      if (!await firstDelivery(tx, input.source, pass.deliveryRef)) {
        throw new StoreError('conflict', 'Pass already used');
      }
    }
    const id = randomUUID();
    const inserted = await tx.insertInto('source_links').values({ id, participant_id: participantId, source: input.source, subject_ref: subjectRef })
      .onConflict(c => c.doNothing()).returning('id').executeTakeFirst();
    if (inserted) {
      // The unique enrollment insert waits for any concurrent disconnect.
      // Invalidate outstanding passes for the same shopper across accounts.
      if (pass) {
        const stale = await tx.selectFrom('source_links').select('id').where('source', '=', input.source)
          .where('subject_ref', '=', subjectRef).where('unlinked_at', '>=', pass.issuedAt).executeTakeFirst();
        if (stale) throw new StoreError('expired', 'Request a fresh pass');
      }
      return inserted.id;
    }
    const existing = await tx.selectFrom('source_links').select('id')
      .where('source', '=', input.source).where('subject_ref', '=', subjectRef)
      .where('participant_id', '=', participantId).where('unlinked_at', 'is', null).executeTakeFirst();
    if (!existing) throw new StoreError('conflict', 'Source subject already linked');
    return existing.id;
  });
}

/** Disconnect stops new deliveries. Prior invitations keep their original expiry. */
export async function unlinkSource(db: Db, participantId: string, source: Source): Promise<number> {
  return db.transaction().execute(async tx => {
    await lockParticipant(tx, participantId, false);
    await sql`DELETE FROM checkout_alerts WHERE link_id IN
      (SELECT id FROM source_links WHERE participant_id = ${participantId} AND source = ${source})`.execute(tx);
    const result = await tx.updateTable('source_links').set({ unlinked_at: sql<Date>`clock_timestamp()` })
      .where('participant_id', '=', participantId).where('source', '=', source).where('unlinked_at', 'is', null)
      .executeTakeFirst();
    return Number(result.numUpdatedRows);
  });
}

export interface SourceHealth {
  source: Source;
  accepted: number;
  duplicate: number;
  ignored: number;
  rejected: number;
  lastSeenAt: Date | null;
  lastAcceptedAt: Date | null;
  lastRejectedAt: Date | null;
  reasons: Record<string, number>;
  /** Source event creation to offer, over offers issued in the last 7 days. */
  offerLatencyMs: { p50: number | null; p95: number | null; samples: number };
}

export async function sourceHealth(db: Db, source: Source): Promise<SourceHealth> {
  const rows = await db.selectFrom('source_health_counts').select(['outcome', 'reason', 'count', 'last_at'])
    .where('source', '=', source).orderBy('outcome').orderBy('reason').execute();
  const health: SourceHealth = {
    source, accepted: 0, duplicate: 0, ignored: 0, rejected: 0,
    lastSeenAt: null, lastAcceptedAt: null, lastRejectedAt: null, reasons: {},
    offerLatencyMs: { p50: null, p95: null, samples: 0 },
  };
  const latest = (current: Date | null, value: Date) => !current || value > current ? value : current;
  for (const row of rows) {
    const n = Number(row.count);
    health[row.outcome] += n;
    health.reasons[row.outcome + '.' + row.reason] = n;
    health.lastSeenAt = latest(health.lastSeenAt, row.last_at);
    if (row.outcome === 'accepted') health.lastAcceptedAt = latest(health.lastAcceptedAt, row.last_at);
    if (row.outcome === 'rejected') health.lastRejectedAt = latest(health.lastRejectedAt, row.last_at);
  }
  const latency = await db.selectFrom('source_purchases')
    .select([
      sql<number | null>`percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM offered_at - source_occurred_at) * 1000)`.as('p50'),
      sql<number | null>`percentile_cont(0.95) WITHIN GROUP (ORDER BY extract(epoch FROM offered_at - source_occurred_at) * 1000)`.as('p95'),
      sql<string>`count(*)`.as('samples'),
    ])
    .where('source', '=', source).where('offered_at', '>', sql<Date>`clock_timestamp() - interval '7 days'`)
    .executeTakeFirstOrThrow();
  health.offerLatencyMs = {
    p50: latency.p50 === null ? null : Math.round(Number(latency.p50)),
    p95: latency.p95 === null ? null : Math.round(Number(latency.p95)),
    samples: Number(latency.samples),
  };
  return health;
}

/** Delivery digests only back retry deduplication; purchase rows keep offers unique after this. */
export async function purgeSourceDeliveries(db: Db, olderThanDays = 7): Promise<bigint> {
  const result = await db.deleteFrom('source_deliveries')
    .where('received_at', '<', sql<Date>`clock_timestamp() - ${olderThanDays} * interval '1 day'`).executeTakeFirst();
  return result.numDeletedRows;
}
