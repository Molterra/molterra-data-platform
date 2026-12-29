import { Kysely, PostgresDialect } from 'kysely';
import type { ColumnType, Generated } from 'kysely';
import pg from 'pg';
import type { AnalyticsEvent } from '../contracts/analytics.ts';

export type { AnalyticsEvent } from '../contracts/analytics.ts';
export type PurchaseCategory = 'groceries' | 'transport' | 'dining' | 'other';
export type ContributionAccessPurpose = 'participant_access_request' | 'pilot_research' | 'security_investigation';
type Instant = ColumnType<Date, Date | undefined, never>;

export interface Database {
  participants: {
    id: string;
    analytics_enabled: Generated<boolean>;
  };
  offers: {
    id: string;
    participant_id: string;
    source_event_id: string;
    analytics_id: string;
    terms_version: string;
    recipient: string;
    purpose: string;
    permitted_field: 'purchase_category';
    retention_days: number;
    reward_cents: number;
    currency: 'USD';
    expires_at: Date;
    created_at: Instant;
  };
  offer_decisions: {
    offer_id: string;
    decision: 'accept' | 'decline';
    decided_at: Instant;
  };
  contributions: {
    offer_id: string;
    decision: Generated<'accept'>;
    category: PurchaseCategory;
    delete_after: Date;
  };
  reward_transfers: {
    offer_id: string;
    decision: Generated<'accept'>;
    debit_account: Generated<'molterra_reward_pool'>;
    credit_participant_id: string;
    amount_cents: number;
    currency: 'USD';
    recorded_at: Instant;
  };
  participant_identities: {
    participant_id: string;
    issuer: string;
    subject: string;
    linked_at: Instant;
  };
  consumer_sessions: {
    token_hash: string;
    participant_id: string;
    created_at: Instant;
    expires_at: Date;
  };
  email_sign_in_codes: {
    email_digest: string;
    code_digest: string;
    attempts_left: number;
    sent_at: ColumnType<Date, Date | undefined, Date>;
    expires_at: Date;
  };
  analytics_outbox: {
    id: string;
    participant_id: string;
    analytics_id: string;
    event: AnalyticsEvent;
    occurred_at: Instant;
    sent_at: Date | null;
    attempts: Generated<number>;
    next_attempt_at: Generated<Date>;
  };
  foundry_outbox: {
    id: string;
    record_id: string;
    participant_id: string;
    seq: number;
    operation: 'upsert' | 'delete';
    schema_version: Generated<string>;
    field: Generated<'purchase_category'>;
    occurred_at: Instant;
    sent_at: Date | null;
    superseded_at: Date | null;
    attempts: Generated<number>;
    next_attempt_at: Generated<Date>;
    last_error_code: string | null;
  };
  participant_erasures: {
    participant_id: string;
    erased_at: Instant;
  };
  retention_sweeps: {
    id: Generated<string>;
    ran_at: Instant;
    deleted: string;
    late: string;
    max_late_seconds: string;
  };
  contribution_access_log: {
    id: Generated<string>;
    accessed_at: Instant;
    login: string;
    active_role: string | null;
    purpose: ContributionAccessPurpose;
    participant_id: string | null;
    rows_returned: number;
  };
  retention_status: {
    overdue_rows: string;
    oldest_overdue_seconds: string;
    last_sweep_at: Date | null;
  };
  foundry_outbox_status: {
    pending_upserts: string;
    pending_deletes: string;
    oldest_pending_seconds: string;
    oldest_pending_upsert_seconds: string;
    oldest_pending_delete_seconds: string;
    deferred_rows: string;
  };
  source_links: {
    id: string;
    participant_id: string;
    source: 'square';
    subject_ref: string;
    linked_at: Instant;
    unlinked_at: Date | null;
  };
  source_deliveries: {
    source: 'square';
    delivery_ref: string;
    received_at: Instant;
  };
  source_purchases: {
    source: 'square';
    purchase_ref: string;
    offer_id: string | null;
    source_occurred_at: Date | null;
    received_at: Instant;
    offered_at: Date | null;
    refunded_at: Date | null;
  };
  offer_withdrawals: {
    offer_id: string;
    reason: 'purchase_refunded';
    withdrawn_at: Instant;
  };
  source_health_counts: {
    source: 'square';
    outcome: 'accepted' | 'duplicate' | 'ignored' | 'rejected';
    reason: string;
    count: Generated<string>;
    last_at: Date;
  };
}

export function openDatabase(connectionString: string): Kysely<Database> {
  const pool = new pg.Pool({ connectionString });
  // node-postgres removes a broken idle client. A later checkout opens a replacement.
  pool.on('error', () => console.warn('PostgreSQL discarded an idle connection.'));
  return new Kysely<Database>({ dialect: new PostgresDialect({ pool }) });
}
