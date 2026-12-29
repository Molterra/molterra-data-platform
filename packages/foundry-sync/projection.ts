import type { PurchaseCategory } from '../db/schema.ts';
import { assertFoundrySyncEvent, type AllowedFoundryField, type FoundrySyncEvent } from './contracts.ts';

interface ProjectedRecord {
  recordId: string;
  field: AllowedFoundryField;
  maxSeq: number;
  seenSeqs: Set<number>;
  tombstoned: boolean;
  termsVersion: string | null;
  recipient: string | null;
  purpose: string | null;
  retainUntilMs: number | null;
  value: PurchaseCategory | null;
}

export interface AggregateQuery {
  field: AllowedFoundryField;
  purpose: string;
  minCount: number;
  asOf?: Date;
}

export type AggregateAnswer =
  | { status: 'withheld'; reason: 'below_threshold' | 'invalid_query' }
  | {
      status: 'released';
      count: number;
      byCategory: Partial<Record<PurchaseCategory, number>>;
      earliestRetainUntil: string;
    };

/**
 * Deterministic local mirror of the Foundry Ontology projection and read-only AIP aggregate contract.
 * Enforces the single-writer boundary: tombstones and expiry permanently mask values, and
 * duplicate or out-of-order upserts can never resurrect deleted data.
 */
export class FoundryProjection {
  private readonly records = new Map<string, ProjectedRecord>();

  ingest(event: FoundrySyncEvent): void {
    assertFoundrySyncEvent(event);
    const existing = this.records.get(event.recordId);
    if (!existing) {
      const seenSeqs = new Set<number>([event.seq]);
      if (event.operation === 'delete') {
        this.records.set(event.recordId, {
          recordId: event.recordId,
          field: event.field,
          maxSeq: event.seq,
          seenSeqs,
          tombstoned: true,
          termsVersion: null,
          recipient: null,
          purpose: null,
          retainUntilMs: null,
          value: null,
        });
      } else {
        this.records.set(event.recordId, {
          recordId: event.recordId,
          field: event.field,
          maxSeq: event.seq,
          seenSeqs,
          tombstoned: false,
          termsVersion: event.termsVersion,
          recipient: event.recipient,
          purpose: event.purpose,
          retainUntilMs: Date.parse(event.retainUntil),
          value: event.value,
        });
      }
      return;
    }

    if (existing.seenSeqs.has(event.seq)) return;
    existing.seenSeqs.add(event.seq);
    if (event.seq > existing.maxSeq) existing.maxSeq = event.seq;

    if (event.operation === 'delete') {
      existing.tombstoned = true;
      existing.termsVersion = null;
      existing.recipient = null;
      existing.purpose = null;
      existing.retainUntilMs = null;
      existing.value = null;
      return;
    }

    // Fail closed: a tombstoned record or an older sequence can never resurrect a value.
    if (existing.tombstoned || event.seq < existing.maxSeq) return;
    existing.termsVersion = event.termsVersion;
    existing.recipient = event.recipient;
    existing.purpose = event.purpose;
    existing.retainUntilMs = Date.parse(event.retainUntil);
    existing.value = event.value;
  }

  activeCount(asOf: Date = new Date()): number {
    const nowMs = Math.max(Date.now(), asOf.getTime());
    if (!Number.isFinite(nowMs)) return 0;
    let count = 0;
    for (const record of this.records.values()) {
      if (!record.tombstoned && record.value !== null && record.retainUntilMs !== null && record.retainUntilMs > nowMs) {
        count++;
      }
    }
    return count;
  }

  /** Read-only aggregate surface for AIP / end-user sharing. Never returns individual records. */
  aggregate(query: AggregateQuery): AggregateAnswer {
    if (!Number.isSafeInteger(query.minCount) || query.minCount < 1 || !query.purpose.trim()) {
      return { status: 'withheld', reason: 'invalid_query' };
    }
    const nowMs = Math.max(Date.now(), query.asOf?.getTime() ?? 0);
    if (!Number.isFinite(nowMs)) return { status: 'withheld', reason: 'invalid_query' };
    const byCategory: Partial<Record<PurchaseCategory, number>> = {};
    let count = 0;
    let earliestMs = Infinity;

    for (const record of this.records.values()) {
      if (record.tombstoned || record.value === null || record.retainUntilMs === null) continue;
      if (record.retainUntilMs <= nowMs) continue;
      if (record.field !== query.field || record.purpose !== query.purpose) continue;
      count++;
      byCategory[record.value] = (byCategory[record.value] ?? 0) + 1;
      if (record.retainUntilMs < earliestMs) earliestMs = record.retainUntilMs;
    }

    if (count < query.minCount) {
      return { status: 'withheld', reason: 'below_threshold' };
    }
    return {
      status: 'released',
      count,
      byCategory,
      earliestRetainUntil: new Date(earliestMs).toISOString(),
    };
  }
}
