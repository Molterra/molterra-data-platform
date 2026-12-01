import { Migrator, sql } from 'kysely';
import type { Kysely, Migration } from 'kysely';
import type { Database } from './schema.ts';

const foundation: Migration = {
  async up(db) {
    await sql`
      CREATE TABLE participants (
        id uuid PRIMARY KEY,
        analytics_enabled boolean NOT NULL DEFAULT false
      );
      CREATE TABLE offers (
        id uuid PRIMARY KEY,
        participant_id uuid NOT NULL REFERENCES participants(id),
        source_event_id uuid NOT NULL UNIQUE,
        analytics_id uuid NOT NULL UNIQUE,
        terms_version text NOT NULL,
        recipient text NOT NULL,
        purpose text NOT NULL,
        permitted_field text NOT NULL CHECK (permitted_field = 'purchase_category'),
        retention_days integer NOT NULL CHECK (retention_days > 0),
        reward_cents integer NOT NULL CHECK (reward_cents > 0),
        currency text NOT NULL CHECK (currency = 'USD'),
        expires_at timestamptz NOT NULL,
        created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        UNIQUE (id, participant_id, reward_cents, currency),
        UNIQUE (participant_id, analytics_id)
      );
      CREATE TABLE offer_decisions (
        offer_id uuid PRIMARY KEY REFERENCES offers(id),
        decision text NOT NULL CHECK (decision IN ('accept', 'decline')),
        decided_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        UNIQUE (offer_id, decision)
      );
      CREATE TABLE contributions (
        offer_id uuid PRIMARY KEY,
        decision text NOT NULL DEFAULT 'accept' CHECK (decision = 'accept'),
        category text NOT NULL CHECK (category IN ('groceries', 'transport', 'dining', 'other')),
        delete_after timestamptz NOT NULL,
        FOREIGN KEY (offer_id, decision) REFERENCES offer_decisions(offer_id, decision)
      );
      CREATE INDEX contributions_retention ON contributions (delete_after);
      -- A transfer has two distinct account types and one amount shared by both legs.
      CREATE TABLE reward_transfers (
        offer_id uuid PRIMARY KEY,
        decision text NOT NULL DEFAULT 'accept' CHECK (decision = 'accept'),
        debit_account text NOT NULL DEFAULT 'molterra_reward_pool' CHECK (debit_account = 'molterra_reward_pool'),
        credit_participant_id uuid NOT NULL,
        amount_cents integer NOT NULL CHECK (amount_cents > 0),
        currency text NOT NULL CHECK (currency = 'USD'),
        recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        FOREIGN KEY (offer_id, decision) REFERENCES offer_decisions(offer_id, decision),
        FOREIGN KEY (offer_id, credit_participant_id, amount_cents, currency)
          REFERENCES offers(id, participant_id, reward_cents, currency)
      );
      CREATE INDEX reward_transfers_participant ON reward_transfers (credit_participant_id);
      CREATE FUNCTION reject_foundation_history_edit() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION 'issued terms, decisions, accepted fields and reward transfers are immutable';
      END;
      $$;
      CREATE TRIGGER offers_immutable BEFORE UPDATE OR DELETE ON offers
        FOR EACH ROW EXECUTE FUNCTION reject_foundation_history_edit();
      CREATE TRIGGER decisions_immutable BEFORE UPDATE OR DELETE ON offer_decisions
        FOR EACH ROW EXECUTE FUNCTION reject_foundation_history_edit();
      CREATE TRIGGER contributions_immutable BEFORE UPDATE ON contributions
        FOR EACH ROW EXECUTE FUNCTION reject_foundation_history_edit();
      CREATE TRIGGER transfers_immutable BEFORE UPDATE OR DELETE ON reward_transfers
        FOR EACH ROW EXECUTE FUNCTION reject_foundation_history_edit();
      CREATE TRIGGER offers_no_truncate BEFORE TRUNCATE ON offers
        FOR EACH STATEMENT EXECUTE FUNCTION reject_foundation_history_edit();
      CREATE TRIGGER decisions_no_truncate BEFORE TRUNCATE ON offer_decisions
        FOR EACH STATEMENT EXECUTE FUNCTION reject_foundation_history_edit();
      CREATE TRIGGER transfers_no_truncate BEFORE TRUNCATE ON reward_transfers
        FOR EACH STATEMENT EXECUTE FUNCTION reject_foundation_history_edit();
      CREATE TABLE analytics_outbox (
        id uuid PRIMARY KEY,
        participant_id uuid NOT NULL,
        analytics_id uuid NOT NULL,
        event text NOT NULL CHECK (event IN ('offer_created','offer_accepted','offer_declined','reward_credited')),
        occurred_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        sent_at timestamptz,
        attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
        next_attempt_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        UNIQUE (analytics_id, event),
        FOREIGN KEY (participant_id, analytics_id) REFERENCES offers(participant_id, analytics_id)
      );
      CREATE INDEX analytics_outbox_due ON analytics_outbox (next_attempt_at) WHERE sent_at IS NULL;
    `.execute(db);
  },
};

const participantIdentity: Migration = {
  async up(db) {
    await sql`
      -- One Molterra Core account maps to one participant. The issuer is the Core
      -- API origin that verified the sign-in, so separate deployments never merge.
      CREATE TABLE participant_identities (
        participant_id uuid PRIMARY KEY REFERENCES participants(id),
        issuer text NOT NULL CHECK (issuer ~ '^https?://[^/]+$'),
        subject uuid NOT NULL,
        linked_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        UNIQUE (issuer, subject)
      );
      -- Only a SHA-256 digest of each bearer token is stored.
      CREATE TABLE consumer_sessions (
        token_hash text PRIMARY KEY CHECK (token_hash ~ '^[0-9a-f]{64}$'),
        participant_id uuid NOT NULL REFERENCES participants(id),
        created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        expires_at timestamptz NOT NULL,
        CHECK (expires_at > created_at)
      );
      CREATE INDEX consumer_sessions_expiry ON consumer_sessions (expires_at);
      CREATE INDEX offers_participant_inbox ON offers (participant_id, created_at DESC);
    `.execute(db);
  },
};

// Square intake keeps keyed digests of source identifiers only. Payment IDs,
// customer IDs, merchant IDs, amounts and receipts never reach these tables.
const sourceIntake: Migration = {
  async up(db) {
    await sql`
      CREATE TABLE source_links (
        id uuid PRIMARY KEY,
        participant_id uuid NOT NULL REFERENCES participants(id),
        source text NOT NULL CHECK (source = 'square'),
        subject_ref uuid NOT NULL,
        linked_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        unlinked_at timestamptz,
        CHECK (unlinked_at IS NULL OR unlinked_at >= linked_at)
      );
      CREATE UNIQUE INDEX source_links_active_subject ON source_links (source, subject_ref) WHERE unlinked_at IS NULL;
      CREATE INDEX source_links_participant ON source_links (participant_id);
      CREATE TABLE source_deliveries (
        source text NOT NULL CHECK (source = 'square'),
        delivery_ref uuid NOT NULL,
        received_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        PRIMARY KEY (source, delivery_ref)
      );
      CREATE INDEX source_deliveries_received ON source_deliveries (received_at);
      CREATE TABLE source_purchases (
        source text NOT NULL CHECK (source = 'square'),
        purchase_ref uuid NOT NULL,
        offer_id uuid UNIQUE REFERENCES offers(id),
        source_occurred_at timestamptz,
        received_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        offered_at timestamptz,
        refunded_at timestamptz,
        PRIMARY KEY (source, purchase_ref),
        CHECK ((offer_id IS NULL) = (offered_at IS NULL))
      );
      CREATE TABLE offer_withdrawals (
        offer_id uuid PRIMARY KEY REFERENCES offers(id),
        reason text NOT NULL CHECK (reason = 'purchase_refunded'),
        withdrawn_at timestamptz NOT NULL DEFAULT clock_timestamp()
      );
      CREATE TRIGGER withdrawals_immutable BEFORE UPDATE OR DELETE ON offer_withdrawals
        FOR EACH ROW EXECUTE FUNCTION reject_foundation_history_edit();
      CREATE TABLE source_health_counts (
        source text NOT NULL CHECK (source = 'square'),
        outcome text NOT NULL CHECK (outcome IN ('accepted', 'duplicate', 'ignored', 'rejected')),
        reason text NOT NULL CHECK (reason ~ '^[a-z_]{1,32}$'),
        count bigint NOT NULL DEFAULT 0 CHECK (count >= 0),
        last_at timestamptz NOT NULL,
        PRIMARY KEY (source, outcome, reason)
      );
    `.execute(db);
  },
};

export async function migrate(db: Kysely<Database>): Promise<void> {
  // Kysely introspects all PostgreSQL schemas. Scope its history and lock to
  // the same schema that will own the application tables.
  const target = await db.selectNoFrom(sql<string | null>`current_schema()`.as('schema')).executeTakeFirstOrThrow();
  if (!target.schema) throw new Error('Select an existing PostgreSQL schema before migrating.');
  const migrator = new Migrator({
    db,
    migrationTableSchema: target.schema,
    provider: { getMigrations: async () => ({
      '001_contributor_foundation': foundation,
      '002_participant_identity': participantIdentity,
      '003_square_source_intake': sourceIntake,
    }) },
  });
  const { error } = await migrator.migrateToLatest();
  if (error) throw error;
}
