import { sql, type Kysely } from 'kysely';
import type { Database } from '../db/index.ts';
import { AnalyticsDeliveryError, type CaptureEvent } from './transport.ts';

/** Bounded development worker. Serialize delivery against per-participant opt-out. */
export async function dispatchNext(db: Kysely<Database>, send: (row: CaptureEvent) => Promise<void>) {
  return db.transaction().execute(async tx => {
    const owner = await tx.selectFrom('participants')
      .innerJoin('analytics_outbox', 'analytics_outbox.participant_id', 'participants.id')
      .select('participants.id')
      .where('participants.analytics_enabled', '=', true)
      .where('analytics_outbox.sent_at', 'is', null)
      .where('analytics_outbox.next_attempt_at', '<=', sql<Date>`now()`)
      .orderBy('analytics_outbox.next_attempt_at')
      .limit(1).forUpdate('participants').skipLocked().executeTakeFirst();
    if (!owner) return 'idle';
    const row = await tx.selectFrom('analytics_outbox')
      .select(['id', 'analytics_id', 'event', 'occurred_at', 'attempts'])
      .where('participant_id', '=', owner.id).where('sent_at', 'is', null)
      .where('next_attempt_at', '<=', sql<Date>`now()`)
      .orderBy('occurred_at').orderBy('id').limit(1).forUpdate().executeTakeFirst();
    if (!row) return 'idle';

    try {
      await send({ id: row.id, analytics_id: row.analytics_id, event: row.event, occurred_at: row.occurred_at });
    } catch (error) {
      const reason = error instanceof AnalyticsDeliveryError ? error.reason : 'sender_failure';
      const status = error instanceof AnalyticsDeliveryError ? error.status : undefined;
      const needsCorrection = reason === 'http_rejected' || reason === 'invalid_event';
      const delaySeconds = needsCorrection ? 3600 : Math.min(3600, 5 * 2 ** Math.min(row.attempts, 10));
      await tx.updateTable('analytics_outbox').set({
        attempts: row.attempts + 1,
        next_attempt_at: sql<Date>`clock_timestamp() + ${delaySeconds} * interval '1 second'`,
      }).where('id', '=', row.id).execute();
      console.warn('Analytics delivery deferred', { reason, status, attempt: row.attempts + 1, retryInSeconds: delaySeconds });
      return 'deferred';
    }
    await tx.updateTable('analytics_outbox').set({ sent_at: sql<Date>`clock_timestamp()`, attempts: row.attempts + 1 })
      .where('id', '=', row.id).execute();
    return 'sent';
  });
}
