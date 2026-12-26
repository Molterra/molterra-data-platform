import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import type { ContributionAccessPurpose, Database, PurchaseCategory } from './schema.ts';

type Db = Kysely<Database>;
const uuidFormat = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** A sweep may run up to this long after a field falls due before the alert fires. Matches the SQL. */
export const retentionGraceSeconds = 2 * 3600;

export interface RetentionSweep {
  ranAt: Date;
  deleted: bigint;
  /** Fields deleted more than the grace period after they fell due: a missed schedule. */
  late: bigint;
  maxLateSeconds: bigint;
}

export interface RetentionStatus {
  overdueRows: bigint;
  oldestOverdueSeconds: bigint;
  lastSweepAt: Date | null;
}

export interface Erasure {
  erasedAt: Date;
  contributionsDeleted: number;
  offersDeleted: number;
  analyticsEventsDeleted: number;
  ledgerOffersRetained: number;
  /** Offer-scoped IDs whose events already reached PostHog and need deletion there. */
  analyticsIds: string[];
}

function participant(value: string): string {
  if (typeof value !== 'string' || !uuidFormat.test(value)) throw new Error('Expected a participant UUID');
  return value.toLowerCase();
}

export async function sweepRetention(db: Db): Promise<RetentionSweep> {
  const { rows: [row] } = await sql<{ ran_at: Date; deleted: string; late: string; max_late_seconds: string }>`
    SELECT ran_at, deleted, late, max_late_seconds FROM run_retention_sweep()`.execute(db);
  if (!row) throw new Error('Retention sweep returned no record');
  return { ranAt: row.ran_at, deleted: BigInt(row.deleted), late: BigInt(row.late), maxLateSeconds: BigInt(row.max_late_seconds) };
}

/** Deletes expired consumer sessions; the deletion role cannot touch live ones. */
export async function sweepExpiredSessions(db: Db): Promise<bigint> {
  const { rows: [row] } = await sql<{ n: string }>`SELECT purge_expired_sessions() AS n`.execute(db);
  return BigInt(row?.n ?? 0);
}

/** Deletes expired email sign-in codes. */
export async function sweepExpiredSignInCodes(db: Db): Promise<bigint> {
  const { rows: [row] } = await sql<{ n: string }>`SELECT purge_expired_sign_in_codes() AS n`.execute(db);
  return BigInt(row?.n ?? 0);
}

/** Deletes source delivery digests older than seven days. */
export async function sweepSourceDeliveries(db: Db): Promise<bigint> {
  const { rows: [row] } = await sql<{ n: string }>`SELECT purge_source_deliveries() AS n`.execute(db);
  return BigInt(row?.n ?? 0);
}

export async function retentionStatus(db: Db): Promise<RetentionStatus> {
  const row = await db.selectFrom('retention_status').selectAll().executeTakeFirstOrThrow();
  return {
    overdueRows: BigInt(row.overdue_rows), oldestOverdueSeconds: BigInt(row.oldest_overdue_seconds),
    lastSweepAt: row.last_sweep_at,
  };
}

/** Counts and ages only, so alert text never carries contributed values. */
export function retentionAlerts(status: RetentionStatus, now: Date, sweep?: RetentionSweep): string[] {
  const alerts: string[] = [];
  if (status.overdueRows > 0n) {
    alerts.push(`${status.overdueRows} contribution field(s) overdue for deletion; oldest ${status.oldestOverdueSeconds}s past due`);
  }
  if (sweep && sweep.late > 0n) {
    alerts.push(`Sweep deleted ${sweep.late} field(s) late; worst ${sweep.maxLateSeconds}s past due (missed schedule)`);
  }
  if (!status.lastSweepAt) alerts.push('No retention sweep has run');
  else if (now.getTime() - status.lastSweepAt.getTime() > retentionGraceSeconds * 1000) {
    alerts.push(`Last retention sweep ran ${Math.floor((now.getTime() - status.lastSweepAt.getTime()) / 1000)}s ago`);
  }
  return alerts;
}

/** Run only after the participant's identity and request have been verified. Idempotent. */
export async function eraseParticipant(db: Db, participantId: string): Promise<Erasure> {
  const { rows: [row] } = await sql<{
    erased_at: Date; contributions_deleted: number; offers_deleted: number; analytics_events_deleted: number;
    ledger_offers_retained: number; analytics_ids: string[];
  }>`SELECT * FROM erase_participant(${participant(participantId)})`.execute(db);
  if (!row) throw new Error('Erasure returned no record');
  return {
    erasedAt: row.erased_at, contributionsDeleted: row.contributions_deleted, offersDeleted: row.offers_deleted,
    analyticsEventsDeleted: row.analytics_events_deleted, ledgerOffersRetained: row.ledger_offers_retained,
    analyticsIds: row.analytics_ids,
  };
}

/** Every call is recorded in `contribution_access_log` and the PostgreSQL server log. */
export async function readContributions(db: Db, purpose: ContributionAccessPurpose, participantId?: string) {
  const target = participantId === undefined ? null : participant(participantId);
  const { rows } = await sql<{ offer_id: string; participant_id: string; category: PurchaseCategory; delete_after: Date }>`
    SELECT * FROM read_contributions(${purpose}, ${target}::uuid)`.execute(db);
  return rows.map(row => ({
    offerId: row.offer_id, participantId: row.participant_id, category: row.category, deleteAfter: row.delete_after,
  }));
}
