import { sql, type Kysely } from 'kysely';
import type { Database, PurchaseCategory } from '../db/schema.ts';
import {
  assertFoundrySyncEvent,
  FOUNDRY_SCHEMA_VERSION,
  type FoundrySyncEvent,
} from './contracts.ts';
import { FoundryDeliveryError, type FoundrySender } from './transport.ts';

type Db = Kysely<Database>;

export type DispatchOutcome = 'idle' | 'sent' | 'superseded' | 'deferred';

export interface FoundryOutboxStatus {
  pendingUpserts: bigint;
  pendingDeletes: bigint;
  oldestPendingSeconds: bigint;
  oldestPendingUpsertSeconds: bigint;
  oldestPendingDeleteSeconds: bigint;
  deferredRows: bigint;
}

interface SyncPayloadRow {
  outbox_id: string;
  record_id: string;
  seq: number;
  operation: 'upsert' | 'delete';
  schema_version: string;
  field: 'purchase_category';
  eligible: boolean;
  terms_version: string | null;
  recipient: string | null;
  purpose: string | null;
  retain_until: Date | null;
  value: PurchaseCategory | null;
}

function classifyError(error: unknown): { code: string; reason: string; status?: number; needsCorrection: boolean } {
  if (error instanceof FoundryDeliveryError) {
    const code = error.status ? `http_${error.status}` : error.reason;
    return {
      code,
      reason: error.reason,
      status: error.status,
      needsCorrection: error.reason === 'http_rejected' || error.reason === 'invalid_event' || error.reason === 'invalid_config',
    };
  }
  return { code: 'sender_failure', reason: 'sender_failure', needsCorrection: false };
}

function buildEvent(payload: SyncPayloadRow): FoundrySyncEvent {
  if (payload.schema_version !== FOUNDRY_SCHEMA_VERSION) {
    throw new FoundryDeliveryError('invalid_event', 'Unsupported schema version in outbox row.');
  }
  if (payload.operation === 'delete') {
    const event: FoundrySyncEvent = {
      schemaVersion: FOUNDRY_SCHEMA_VERSION,
      eventId: payload.outbox_id,
      recordId: payload.record_id,
      seq: payload.seq,
      field: payload.field,
      operation: 'delete',
    };
    return event;
  }
  if (!payload.terms_version || !payload.recipient || !payload.purpose || !payload.retain_until || !payload.value) {
    throw new FoundryDeliveryError('invalid_event', 'Incomplete upsert payload.');
  }
  const event: FoundrySyncEvent = {
    schemaVersion: FOUNDRY_SCHEMA_VERSION,
    eventId: payload.outbox_id,
    recordId: payload.record_id,
    seq: payload.seq,
    field: payload.field,
    operation: 'upsert',
    termsVersion: payload.terms_version,
    recipient: payload.recipient,
    purpose: payload.purpose,
    retainUntil: payload.retain_until.toISOString(),
    value: payload.value,
  };
  return event;
}

/**
 * Dispatches one due Foundry outbox row, serialized per participant.
 * Delete tombstones always take priority over upserts, and upserts recheck active consent and retention.
 */
export async function dispatchNextFoundry(db: Db, send: FoundrySender): Promise<DispatchOutcome> {
  return db.transaction().execute(async tx => {
    const { rows: [claim] } = await sql<{ owner: string | null }>`SELECT lock_due_foundry_owner() AS owner`.execute(tx);
    if (!claim?.owner) return 'idle';
    const row = await tx.selectFrom('foundry_outbox')
      .select(['id', 'operation', 'attempts'])
      .where('participant_id', '=', claim.owner)
      .where('sent_at', 'is', null)
      .where('superseded_at', 'is', null)
      .where('next_attempt_at', '<=', sql<Date>`clock_timestamp()`)
      .orderBy(sql`CASE WHEN operation = 'delete' THEN 0 ELSE 1 END`)
      .orderBy('next_attempt_at')
      .orderBy('seq')
      .orderBy('id')
      .limit(1)
      .forUpdate()
      .skipLocked()
      .executeTakeFirst();
    if (!row) return 'idle';

    const { rows: [payload] } = await sql<SyncPayloadRow>`
      SELECT * FROM read_foundry_sync_payload(${row.id}::uuid)
    `.execute(tx);
    if (!payload || !payload.eligible) {
      await tx.updateTable('foundry_outbox')
        .set({ superseded_at: sql<Date>`clock_timestamp()`, last_error_code: null })
        .where('id', '=', row.id)
        .execute();
      return 'superseded';
    }

    try {
      let event: FoundrySyncEvent;
      try {
        event = buildEvent(payload);
        assertFoundrySyncEvent(event);
      } catch {
        throw new FoundryDeliveryError('invalid_event', 'Foundry projection failed validation.');
      }
      await send(event);
    } catch (error) {
      const { code, reason, status, needsCorrection } = classifyError(error);
      // Tombstones cap backoff at 5 minutes so erasure/expiry converges quickly.
      const maxDelay = row.operation === 'delete' ? 300 : 3600;
      const delaySeconds = needsCorrection
        ? maxDelay
        : Math.min(maxDelay, 5 * 2 ** Math.min(row.attempts, 10));
      await tx.updateTable('foundry_outbox').set({
        attempts: row.attempts + 1,
        next_attempt_at: sql<Date>`clock_timestamp() + ${delaySeconds} * interval '1 second'`,
        last_error_code: code,
      }).where('id', '=', row.id).execute();
      console.warn('Foundry sync deferred', {
        operation: row.operation, reason, status, attempt: row.attempts + 1, retryInSeconds: delaySeconds,
      });
      return 'deferred';
    }

    await tx.updateTable('foundry_outbox').set({
      sent_at: sql<Date>`clock_timestamp()`,
      attempts: row.attempts + 1,
      last_error_code: null,
    }).where('id', '=', row.id).execute();
    return 'sent';
  });
}

export async function foundryOutboxStatus(db: Db): Promise<FoundryOutboxStatus> {
  const row = await db.selectFrom('foundry_outbox_status').selectAll().executeTakeFirstOrThrow();
  return {
    pendingUpserts: BigInt(row.pending_upserts),
    pendingDeletes: BigInt(row.pending_deletes),
    oldestPendingSeconds: BigInt(row.oldest_pending_seconds),
    oldestPendingUpsertSeconds: BigInt(row.oldest_pending_upsert_seconds),
    oldestPendingDeleteSeconds: BigInt(row.oldest_pending_delete_seconds),
    deferredRows: BigInt(row.deferred_rows),
  };
}

/** Counts and ages only, so alert text never carries contributed values. */
export function foundryOutboxAlerts(status: FoundryOutboxStatus, maxLagSeconds = 300): string[] {
  const alerts: string[] = [];
  if (status.pendingDeletes > 0n && status.oldestPendingDeleteSeconds > BigInt(maxLagSeconds)) {
    alerts.push(`${status.pendingDeletes} Foundry delete tombstone(s) pending; oldest ${status.oldestPendingDeleteSeconds}s`);
  }
  if (status.deferredRows > 0n) {
    alerts.push(`${status.deferredRows} Foundry outbox row(s) deferred after delivery errors`);
  }
  if (status.pendingUpserts > 0n && status.oldestPendingUpsertSeconds > BigInt(maxLagSeconds * 4)) {
    alerts.push(`${status.pendingUpserts} Foundry upsert(s) lagging; oldest ${status.oldestPendingUpsertSeconds}s`);
  }
  return alerts;
}
