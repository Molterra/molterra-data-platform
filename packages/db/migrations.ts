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

// Group roles are cluster-wide and NOLOGIN. Operators grant them to dedicated logins;
// the login that runs migrations owns the schema and is never used by the service.
export const databaseRoles = {
  app: 'molterra_consumer_app',
  reporting: 'molterra_consumer_reporting',
  deletion: 'molterra_consumer_deletion',
  foundrySync: 'molterra_consumer_foundry_sync',
} as const;

const governance: Migration = {
  async up(db) {
    const { schema } = await db.selectNoFrom(sql<string>`current_schema()`.as('schema')).executeTakeFirstOrThrow();
    const path = sql`SET search_path = ${sql.id(schema)}, pg_temp`;
    const s = sql.id(schema);
    const app = sql.id(databaseRoles.app);
    const reporting = sql.id(databaseRoles.reporting);
    const deletion = sql.id(databaseRoles.deletion);
    const names = sql.raw(Object.values(databaseRoles).map(name => `'${name}'`).join(', '));
    await sql`
      DO $roles$
      DECLARE r text;
      BEGIN
        IF EXISTS (SELECT 1 FROM unnest(ARRAY[${names}]) AS wanted(name)
            WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = wanted.name))
          AND NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = current_user AND (rolsuper OR rolcreaterole)) THEN
          RAISE EXCEPTION 'Migration 004 creates the consumer database roles; run it once as a login with CREATEROLE'
            USING ERRCODE = '42501', HINT = 'Locally: ALTER ROLE <you> CREATEROLE, or migrate as the cluster superuser.';
        END IF;
        FOREACH r IN ARRAY ARRAY[${names}] LOOP
          IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            BEGIN
              EXECUTE format('CREATE ROLE %I NOLOGIN', r);
            EXCEPTION WHEN duplicate_object OR unique_violation THEN NULL;
            END;
          END IF;
          IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r
              AND (rolsuper OR rolcanlogin OR rolcreaterole OR rolcreatedb OR rolbypassrls OR rolreplication)) THEN
            RAISE EXCEPTION 'Role % must be a NOLOGIN group role without administrative attributes', r;
          END IF;
        END LOOP;
      END
      $roles$;

      CREATE TABLE participant_erasures (
        participant_id uuid PRIMARY KEY REFERENCES participants(id),
        erased_at timestamptz NOT NULL DEFAULT clock_timestamp()
      );
      CREATE TABLE retention_sweeps (
        id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        ran_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        deleted bigint NOT NULL CHECK (deleted >= 0),
        late bigint NOT NULL CHECK (late >= 0),
        max_late_seconds bigint NOT NULL CHECK (max_late_seconds >= 0)
      );
      -- Records who read contribution values and why. It never stores the values.
      CREATE TABLE contribution_access_log (
        id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        accessed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        login text NOT NULL,
        active_role text,
        purpose text NOT NULL CHECK (purpose IN ('participant_access_request', 'pilot_research', 'security_investigation')),
        participant_id uuid,
        rows_returned integer NOT NULL CHECK (rows_returned >= 0)
      );
      CREATE FUNCTION reject_audit_edit() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION 'erasure, retention and access records are append-only';
      END;
      $$;
      CREATE TRIGGER erasures_append_only BEFORE UPDATE OR DELETE ON participant_erasures
        FOR EACH ROW EXECUTE FUNCTION reject_audit_edit();
      CREATE TRIGGER sweeps_append_only BEFORE UPDATE OR DELETE ON retention_sweeps
        FOR EACH ROW EXECUTE FUNCTION reject_audit_edit();
      CREATE TRIGGER access_log_append_only BEFORE UPDATE OR DELETE ON contribution_access_log
        FOR EACH ROW EXECUTE FUNCTION reject_audit_edit();
      CREATE TRIGGER erasures_no_truncate BEFORE TRUNCATE ON participant_erasures
        FOR EACH STATEMENT EXECUTE FUNCTION reject_audit_edit();
      CREATE TRIGGER sweeps_no_truncate BEFORE TRUNCATE ON retention_sweeps
        FOR EACH STATEMENT EXECUTE FUNCTION reject_audit_edit();
      CREATE TRIGGER access_log_no_truncate BEFORE TRUNCATE ON contribution_access_log
        FOR EACH STATEMENT EXECUTE FUNCTION reject_audit_edit();

      -- Offer history stays immutable except inside erase_participant, which may delete
      -- the participant's unpaid offers and replace the merchant and analytics links on
      -- offers that back a reward transfer. Only the schema owner holds those privileges.
      CREATE FUNCTION guard_offer_history() RETURNS trigger LANGUAGE plpgsql ${path} AS $$
      DECLARE erasing text := nullif(current_setting('molterra.erasing_participant', true), '');
      BEGIN
        IF erasing IS NOT NULL THEN
          IF TG_TABLE_NAME = 'offers' THEN
            IF OLD.participant_id::text = erasing THEN
              IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
              IF (to_jsonb(NEW) - 'source_event_id' - 'analytics_id') = (to_jsonb(OLD) - 'source_event_id' - 'analytics_id') THEN
                RETURN NEW;
              END IF;
            END IF;
          ELSIF TG_OP = 'DELETE' THEN
            IF EXISTS (SELECT 1 FROM offers WHERE id = OLD.offer_id AND participant_id::text = erasing) THEN
              RETURN OLD;
            END IF;
          END IF;
        END IF;
        RAISE EXCEPTION 'issued terms, decisions, accepted fields and reward transfers are immutable';
      END;
      $$;
      DROP TRIGGER offers_immutable ON offers;
      CREATE TRIGGER offers_immutable BEFORE UPDATE OR DELETE ON offers
        FOR EACH ROW EXECUTE FUNCTION guard_offer_history();
      DROP TRIGGER decisions_immutable ON offer_decisions;
      CREATE TRIGGER decisions_immutable BEFORE UPDATE OR DELETE ON offer_decisions
        FOR EACH ROW EXECUTE FUNCTION guard_offer_history();
      DROP TRIGGER withdrawals_immutable ON offer_withdrawals;
      CREATE TRIGGER withdrawals_immutable BEFORE UPDATE OR DELETE ON offer_withdrawals
        FOR EACH ROW EXECUTE FUNCTION guard_offer_history();

      CREATE FUNCTION reject_erased_participant() RETURNS trigger LANGUAGE plpgsql ${path} AS $$
      DECLARE subject uuid;
      BEGIN
        IF TG_TABLE_NAME = 'participants' THEN
          IF NOT NEW.analytics_enabled THEN RETURN NEW; END IF;
          subject := NEW.id;
        ELSE
          subject := NEW.participant_id;
          -- Waits out an erasure in progress, which holds the row FOR UPDATE.
          PERFORM 1 FROM participants WHERE id = subject FOR KEY SHARE;
        END IF;
        IF EXISTS (SELECT 1 FROM participant_erasures WHERE participant_id = subject) THEN
          RAISE EXCEPTION 'participant account was erased' USING ERRCODE = 'MTE01';
        END IF;
        RETURN NEW;
      END;
      $$;
      CREATE TRIGGER participants_not_erased BEFORE UPDATE ON participants
        FOR EACH ROW EXECUTE FUNCTION reject_erased_participant();
      CREATE TRIGGER offers_not_erased BEFORE INSERT ON offers
        FOR EACH ROW EXECUTE FUNCTION reject_erased_participant();
      CREATE TRIGGER analytics_not_erased BEFORE INSERT ON analytics_outbox
        FOR EACH ROW EXECUTE FUNCTION reject_erased_participant();
      CREATE TRIGGER identities_not_erased BEFORE INSERT ON participant_identities
        FOR EACH ROW EXECUTE FUNCTION reject_erased_participant();
      CREATE TRIGGER sessions_not_erased BEFORE INSERT ON consumer_sessions
        FOR EACH ROW EXECUTE FUNCTION reject_erased_participant();
      CREATE TRIGGER source_links_not_erased BEFORE INSERT ON source_links
        FOR EACH ROW EXECUTE FUNCTION reject_erased_participant();

      -- Delivery digests back only retry deduplication; the deletion job removes week-old ones.
      CREATE FUNCTION purge_source_deliveries() RETURNS bigint
        LANGUAGE sql VOLATILE SECURITY DEFINER ${path} AS $$
        WITH gone AS (DELETE FROM source_deliveries WHERE received_at < clock_timestamp() - interval '7 days' RETURNING 1)
        SELECT count(*) FROM gone
      $$;

      -- The deletion job removes only expired sessions, never live ones.
      CREATE FUNCTION purge_expired_sessions() RETURNS bigint
        LANGUAGE sql VOLATILE SECURITY DEFINER ${path} AS $$
        WITH gone AS (DELETE FROM consumer_sessions WHERE expires_at <= clock_timestamp() RETURNING 1)
        SELECT count(*) FROM gone
      $$;

      -- A category is written only in the transaction that records its acceptance, so it
      -- cannot be restored after a retention sweep or an erasure.
      CREATE FUNCTION require_acceptance_in_transaction() RETURNS trigger LANGUAGE plpgsql ${path} AS $$
      BEGIN
        IF NOT EXISTS (SELECT 1 FROM offer_decisions WHERE offer_id = NEW.offer_id AND decision = 'accept'
            AND xmin = pg_current_xact_id()::xid) THEN
          RAISE EXCEPTION 'a category is stored only with its acceptance' USING ERRCODE = 'MTE02';
        END IF;
        RETURN NEW;
      END;
      $$;
      CREATE TRIGGER contributions_with_acceptance BEFORE INSERT ON contributions
        FOR EACH ROW EXECUTE FUNCTION require_acceptance_in_transaction();

      -- Lets the service detect a conflicting replay without holding read access to categories.
      CREATE FUNCTION accepted_category_differs(p_offer uuid, p_category text) RETURNS boolean
        LANGUAGE sql STABLE SECURITY DEFINER ${path} AS $$
        SELECT EXISTS (SELECT 1 FROM contributions WHERE offer_id = p_offer AND category <> p_category)
      $$;

      -- Fields more than two hours past due count as overdue: an hourly sweep missed twice.
      CREATE FUNCTION run_retention_sweep() RETURNS retention_sweeps
        LANGUAGE plpgsql SECURITY DEFINER ${path} AS $$
      DECLARE result retention_sweeps;
      BEGIN
        WITH removed AS (
          DELETE FROM contributions WHERE delete_after <= statement_timestamp() RETURNING delete_after
        )
        INSERT INTO retention_sweeps (deleted, late, max_late_seconds)
        SELECT count(*),
          count(*) FILTER (WHERE delete_after <= statement_timestamp() - interval '2 hours'),
          coalesce(floor(extract(epoch FROM statement_timestamp() - min(delete_after))), 0)
        FROM removed
        RETURNING * INTO result;
        RETURN result;
      END;
      $$;
      CREATE VIEW retention_status AS
        SELECT overdue.overdue_rows, overdue.oldest_overdue_seconds, sweeps.last_sweep_at
        FROM (
          SELECT count(*) AS overdue_rows,
            coalesce(floor(extract(epoch FROM statement_timestamp() - min(delete_after))), 0)::bigint AS oldest_overdue_seconds
          FROM contributions WHERE delete_after <= statement_timestamp() - interval '2 hours'
        ) overdue, (SELECT max(ran_at) AS last_sweep_at FROM retention_sweeps) sweeps;

      -- Whole-account erasure. Keeps only the accepted offers' terms, decisions and reward
      -- transfers that make up the balanced ledger, with merchant and analytics links replaced.
      -- The Core sign-in link goes too, so a later sign-in starts a new participant.
      CREATE FUNCTION erase_participant(target uuid) RETURNS TABLE (
        erased_at timestamptz, contributions_deleted integer, offers_deleted integer,
        analytics_events_deleted integer, ledger_offers_retained integer, analytics_ids uuid[]
      ) LANGUAGE plpgsql SECURITY DEFINER ${path} AS $$
      DECLARE
        n_contributions integer; n_offers integer; n_events integer; n_retained integer; ids uuid[] := '{}';
        repeat boolean;
      BEGIN
        -- Square intake locks a purchase before its participant; take them in the same order.
        PERFORM 1 FROM source_purchases p JOIN offers o ON o.id = p.offer_id WHERE o.participant_id = target FOR UPDATE OF p;
        PERFORM 1 FROM participants WHERE id = target FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'participant not found' USING ERRCODE = 'P0002'; END IF;
        repeat := EXISTS (SELECT 1 FROM participant_erasures WHERE participant_id = target);
        PERFORM set_config('molterra.erasing_participant', target::text, true);
        -- Every original offer ID, not only those marked sent: a delivery can reach PostHog
        -- and roll back, and revocation deletes unsent rows. Deleting an unknown ID is harmless.
        IF NOT repeat THEN
          SELECT coalesce(array_agg(analytics_id ORDER BY analytics_id), '{}') INTO ids
            FROM offers WHERE participant_id = target;
        END IF;
        DELETE FROM consumer_sessions WHERE participant_id = target;
        DELETE FROM participant_identities WHERE participant_id = target;
        DELETE FROM source_links WHERE participant_id = target;
        DELETE FROM source_purchases p USING offers o WHERE p.offer_id = o.id AND o.participant_id = target;
        DELETE FROM offer_withdrawals w USING offers o WHERE w.offer_id = o.id AND o.participant_id = target;
        DELETE FROM analytics_outbox WHERE participant_id = target;
        GET DIAGNOSTICS n_events = ROW_COUNT;
        DELETE FROM contributions c USING offers o WHERE c.offer_id = o.id AND o.participant_id = target;
        GET DIAGNOSTICS n_contributions = ROW_COUNT;
        DELETE FROM offer_decisions d USING offers o WHERE d.offer_id = o.id AND o.participant_id = target
          AND NOT EXISTS (SELECT 1 FROM reward_transfers t WHERE t.offer_id = o.id);
        DELETE FROM offers o WHERE o.participant_id = target
          AND NOT EXISTS (SELECT 1 FROM reward_transfers t WHERE t.offer_id = o.id);
        GET DIAGNOSTICS n_offers = ROW_COUNT;
        IF NOT repeat THEN
          UPDATE offers SET source_event_id = gen_random_uuid(), analytics_id = gen_random_uuid()
            WHERE participant_id = target;
        END IF;
        SELECT count(*) INTO n_retained FROM offers WHERE participant_id = target;
        UPDATE participants SET analytics_enabled = false WHERE id = target AND analytics_enabled;
        INSERT INTO participant_erasures (participant_id) VALUES (target) ON CONFLICT DO NOTHING;
        PERFORM set_config('molterra.erasing_participant', '', true);
        RETURN QUERY SELECT e.erased_at, n_contributions, n_offers, n_events, n_retained, ids
          FROM participant_erasures e WHERE e.participant_id = target;
      END;
      $$;

      -- The only read path for contribution values outside the write path. The table row is
      -- the queryable record; the server log line also survives a rolled-back transaction.
      CREATE FUNCTION read_contributions(p_purpose text, p_participant uuid DEFAULT NULL)
        RETURNS TABLE (offer_id uuid, participant_id uuid, category text, delete_after timestamptz)
        LANGUAGE plpgsql SECURITY DEFINER ${path} AS $$
      DECLARE n integer; active text := nullif(current_setting('role'), 'none');
      BEGIN
        IF p_purpose IS NULL OR p_purpose NOT IN ('participant_access_request', 'pilot_research', 'security_investigation') THEN
          RAISE EXCEPTION 'unknown contribution access purpose' USING ERRCODE = '22023';
        END IF;
        IF p_purpose = 'participant_access_request' AND p_participant IS NULL THEN
          RAISE EXCEPTION 'an access request names one participant' USING ERRCODE = '22023';
        END IF;
        RETURN QUERY SELECT c.offer_id, o.participant_id, c.category, c.delete_after
          FROM contributions c JOIN offers o ON o.id = c.offer_id
          WHERE (p_participant IS NULL OR o.participant_id = p_participant)
            AND c.delete_after > statement_timestamp()
          ORDER BY c.delete_after, c.offer_id;
        GET DIAGNOSTICS n = ROW_COUNT;
        INSERT INTO contribution_access_log (login, active_role, purpose, participant_id, rows_returned)
          VALUES (session_user, active, p_purpose, p_participant, n);
        RAISE LOG 'contribution access: login=% role=% purpose=% participant=% rows=%',
          session_user, coalesce(active, '-'), p_purpose, coalesce(p_participant::text, 'all'), n;
      END;
      $$;

      REVOKE ALL ON FUNCTION accepted_category_differs(uuid, text), run_retention_sweep(),
        purge_expired_sessions(), purge_source_deliveries(), erase_participant(uuid), read_contributions(text, uuid) FROM PUBLIC;
      GRANT USAGE ON SCHEMA ${s} TO ${app}, ${reporting}, ${deletion};

      GRANT SELECT, INSERT ON participants, offers, offer_decisions TO ${app};
      GRANT UPDATE (analytics_enabled) ON participants TO ${app};
      GRANT INSERT ON contributions TO ${app};
      GRANT SELECT, INSERT ON reward_transfers, participant_identities TO ${app};
      GRANT SELECT, INSERT, DELETE ON consumer_sessions TO ${app};
      GRANT SELECT, INSERT ON source_deliveries, offer_withdrawals TO ${app};
      GRANT SELECT, INSERT, UPDATE (unlinked_at) ON source_links TO ${app};
      GRANT SELECT, INSERT, UPDATE (offer_id, offered_at, refunded_at) ON source_purchases TO ${app};
      GRANT SELECT, INSERT, UPDATE (count, last_at) ON source_health_counts TO ${app};
      GRANT SELECT, INSERT, DELETE ON analytics_outbox TO ${app};
      GRANT UPDATE (sent_at, attempts, next_attempt_at) ON analytics_outbox TO ${app};
      GRANT SELECT ON participant_erasures TO ${app};
      GRANT EXECUTE ON FUNCTION accepted_category_differs(uuid, text) TO ${app};

      GRANT SELECT (id, participant_id, terms_version, recipient, purpose, permitted_field, retention_days,
        reward_cents, currency, expires_at, created_at) ON offers TO ${reporting};
      GRANT SELECT ON offer_decisions, reward_transfers, participant_erasures, retention_sweeps,
        contribution_access_log, retention_status TO ${reporting};
      GRANT EXECUTE ON FUNCTION read_contributions(text, uuid) TO ${reporting};

      GRANT SELECT ON retention_status TO ${deletion};
      GRANT EXECUTE ON FUNCTION run_retention_sweep(), purge_expired_sessions(), purge_source_deliveries(),
        erase_participant(uuid) TO ${deletion};
      GRANT SELECT ON source_health_counts, offer_withdrawals TO ${reporting};
      GRANT SELECT (source, source_occurred_at, offered_at) ON source_purchases TO ${reporting};
    `.execute(db);
  },
};

// A single replaceable alert per paired shopper. The inbox, not this cursor,
// contains the complete set of open offers. Account erasure deletes source_links.
const checkoutAlerts: Migration = {
  async up(db) {
    const app = sql.id(databaseRoles.app);
    await sql`
      CREATE TABLE checkout_alerts (
        link_id uuid PRIMARY KEY REFERENCES source_links(id) ON DELETE CASCADE,
        device text UNIQUE NOT NULL CHECK (device ~ '^[a-f0-9]{32,200}$' AND length(device) % 2 = 0),
        expires_at timestamptz NOT NULL DEFAULT clock_timestamp() + interval '30 days',
        pending uuid REFERENCES offers(id) ON DELETE SET NULL,
        attempts integer NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5),
        next_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        quiet_until timestamptz NOT NULL DEFAULT '-infinity'
      );
      CREATE INDEX checkout_alerts_due ON checkout_alerts (next_at) WHERE pending IS NOT NULL;
      GRANT SELECT, INSERT, UPDATE, DELETE ON checkout_alerts TO ${app};
    `.execute(db);
  },
};

// Email sign-in keeps keyed digests only: never the address or the code. One live code per address.
const emailSignIn: Migration = {
  async up(db) {
    const { schema } = await db.selectNoFrom(sql<string>`current_schema()`.as('schema')).executeTakeFirstOrThrow();
    const path = sql`SET search_path = ${sql.id(schema)}, pg_temp`;
    const app = sql.id(databaseRoles.app);
    const deletion = sql.id(databaseRoles.deletion);
    await sql`
      CREATE TABLE email_sign_in_codes (
        email_digest text PRIMARY KEY CHECK (email_digest ~ '^[0-9a-f]{64}$'),
        code_digest text NOT NULL CHECK (code_digest ~ '^[0-9a-f]{64}$'),
        attempts_left smallint NOT NULL CHECK (attempts_left >= 0),
        sent_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        expires_at timestamptz NOT NULL,
        CHECK (expires_at > sent_at)
      );
      CREATE INDEX email_sign_in_codes_expiry ON email_sign_in_codes (expires_at);

      CREATE FUNCTION purge_expired_sign_in_codes() RETURNS bigint
        LANGUAGE sql VOLATILE SECURITY DEFINER ${path} AS $$
        WITH gone AS (DELETE FROM email_sign_in_codes WHERE expires_at <= clock_timestamp() RETURNING 1)
        SELECT count(*) FROM gone
      $$;
      REVOKE ALL ON FUNCTION purge_expired_sign_in_codes() FROM PUBLIC;
      GRANT SELECT, INSERT, DELETE ON email_sign_in_codes TO ${app};
      GRANT UPDATE (code_digest, attempts_left, sent_at, expires_at) ON email_sign_in_codes TO ${app};
      GRANT EXECUTE ON FUNCTION purge_expired_sign_in_codes() TO ${deletion};
    `.execute(db);
  },
};

const accountSetup: Migration = {
  async up(db) {
    const app = sql.id(databaseRoles.app);
    await sql`
      CREATE TABLE account_setup (
        participant_id uuid PRIMARY KEY REFERENCES participant_identities(participant_id) ON DELETE CASCADE,
        terms text NOT NULL CHECK (terms = 'account-v1'),
        first_name text NOT NULL CHECK (length(first_name) BETWEEN 1 AND 60),
        last_name text NOT NULL CHECK (length(last_name) BETWEEN 1 AND 60),
        birth_date date NOT NULL,
        state text NOT NULL CHECK (state ~ '^[A-Z]{2}$'),
        zip text NOT NULL CHECK (zip ~ '^[0-9]{5}$'),
        areas text[] NOT NULL CHECK (areas <@ ARRAY['purchases','rides','assistants','places','bills','merchants']),
        reward_program boolean NOT NULL,
        precise_location boolean NOT NULL,
        saved_at timestamptz NOT NULL DEFAULT clock_timestamp()
      );
      CREATE TRIGGER setup_not_erased BEFORE INSERT OR UPDATE ON account_setup
        FOR EACH ROW EXECUTE FUNCTION reject_erased_participant();
      GRANT SELECT, INSERT, UPDATE (areas, reward_program, precise_location, saved_at) ON account_setup TO ${app};
    `.execute(db);
  },
};

const foundryOutbox: Migration = {
  async up(db) {
    const { schema } = await db.selectNoFrom(sql<string>`current_schema()`.as('schema')).executeTakeFirstOrThrow();
    const path = sql`SET search_path = ${sql.id(schema)}, pg_temp`;
    const s = sql.id(schema);
    const app = sql.id(databaseRoles.app);
    const reporting = sql.id(databaseRoles.reporting);
    const foundrySync = sql.id(databaseRoles.foundrySync);
    const syncRoleName = sql.raw(`'${databaseRoles.foundrySync}'`);
    await sql`
      DO $role$
      DECLARE r text := ${syncRoleName};
      BEGIN
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
          IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = current_user AND (rolsuper OR rolcreaterole)) THEN
            RAISE EXCEPTION 'Migration 005 creates the Foundry sync role; run it once as a login with CREATEROLE'
              USING ERRCODE = '42501', HINT = 'Locally: ALTER ROLE <you> CREATEROLE, or migrate as the cluster superuser.';
          END IF;
          BEGIN
            EXECUTE format('CREATE ROLE %I NOLOGIN', r);
          EXCEPTION WHEN duplicate_object OR unique_violation THEN NULL;
          END;
        END IF;
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r
            AND (rolsuper OR rolcanlogin OR rolcreaterole OR rolcreatedb OR rolbypassrls OR rolreplication)) THEN
          RAISE EXCEPTION 'Role % must be a NOLOGIN group role without administrative attributes', r;
        END IF;
      END
      $role$;

      -- One-way outbox from Postgres (authoritative for consent, identity and credits) to Foundry.
      -- Never stores contributed values; the sync worker reads still-valid fields at dispatch time.
      CREATE TABLE foundry_outbox (
        id uuid PRIMARY KEY,
        record_id uuid NOT NULL REFERENCES offers(id),
        participant_id uuid NOT NULL REFERENCES participants(id),
        seq integer NOT NULL CHECK (seq > 0),
        operation text NOT NULL CHECK (operation IN ('upsert', 'delete')),
        schema_version text NOT NULL DEFAULT 'consumer-contribution-v1',
        field text NOT NULL DEFAULT 'purchase_category' CHECK (field = 'purchase_category'),
        occurred_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        sent_at timestamptz,
        superseded_at timestamptz,
        attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
        next_attempt_at timestamptz NOT NULL DEFAULT clock_timestamp(),
        last_error_code text CHECK (last_error_code IS NULL OR last_error_code ~ '^[a-z0-9_]{2,48}$'),
        CHECK (NOT (sent_at IS NOT NULL AND superseded_at IS NOT NULL)),
        UNIQUE (record_id, seq)
      );
      CREATE UNIQUE INDEX foundry_outbox_one_upsert ON foundry_outbox (record_id) WHERE operation = 'upsert';
      CREATE UNIQUE INDEX foundry_outbox_one_delete ON foundry_outbox (record_id) WHERE operation = 'delete';
      CREATE INDEX foundry_outbox_due ON foundry_outbox (participant_id, next_attempt_at)
        WHERE sent_at IS NULL AND superseded_at IS NULL;

      CREATE FUNCTION guard_foundry_outbox_insert() RETURNS trigger LANGUAGE plpgsql ${path} AS $$
      BEGIN
        IF NOT EXISTS (SELECT 1 FROM offers WHERE id = NEW.record_id AND participant_id = NEW.participant_id) THEN
          RAISE EXCEPTION 'outbox record must match offer participant' USING ERRCODE = '23503';
        END IF;
        IF NEW.operation = 'upsert' THEN
          PERFORM 1 FROM participants WHERE id = NEW.participant_id FOR KEY SHARE;
          IF EXISTS (SELECT 1 FROM participant_erasures WHERE participant_id = NEW.participant_id) THEN
            RAISE EXCEPTION 'participant account was erased' USING ERRCODE = 'MTE01';
          END IF;
          IF NOT EXISTS (SELECT 1 FROM offer_decisions WHERE offer_id = NEW.record_id AND decision = 'accept'
              AND xmin = pg_current_xact_id()::xid) THEN
            RAISE EXCEPTION 'a Foundry upsert is queued only with its acceptance' USING ERRCODE = 'MTE03';
          END IF;
        ELSIF NEW.operation = 'delete' THEN
          IF current_user <> (SELECT r.rolname FROM pg_roles r JOIN pg_class c ON c.relowner = r.oid WHERE c.oid = TG_RELID) THEN
            RAISE EXCEPTION 'a Foundry delete tombstone is queued only by authorized deletion routines' USING ERRCODE = '42501';
          END IF;
        END IF;
        RETURN NEW;
      END;
      $$;
      CREATE TRIGGER foundry_outbox_insert_guard BEFORE INSERT ON foundry_outbox
        FOR EACH ROW EXECUTE FUNCTION guard_foundry_outbox_insert();

      CREATE FUNCTION reject_foundry_outbox_delete() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION 'foundry outbox records and tombstones cannot be deleted';
      END;
      $$;
      CREATE TRIGGER foundry_outbox_no_delete BEFORE DELETE ON foundry_outbox
        FOR EACH ROW EXECUTE FUNCTION reject_foundry_outbox_delete();
      CREATE TRIGGER foundry_outbox_no_truncate BEFORE TRUNCATE ON foundry_outbox
        FOR EACH STATEMENT EXECUTE FUNCTION reject_foundry_outbox_delete();

      -- Rechecks consent, erasure, tombstone and retention at dispatch time so stale data never leaves Postgres.
      CREATE FUNCTION read_foundry_sync_payload(p_outbox_id uuid) RETURNS TABLE (
        outbox_id uuid, record_id uuid, seq integer, operation text, schema_version text, field text,
        eligible boolean, terms_version text, recipient text, purpose text, retain_until timestamptz, value text
      ) LANGUAGE plpgsql STABLE SECURITY DEFINER ${path} AS $$
      DECLARE row foundry_outbox;
      BEGIN
        SELECT * INTO row FROM foundry_outbox WHERE id = p_outbox_id;
        IF NOT FOUND THEN RETURN; END IF;
        IF row.operation = 'delete' THEN
          IF NOT EXISTS (SELECT 1 FROM participant_erasures WHERE participant_id = row.participant_id)
             AND EXISTS (SELECT 1 FROM contributions WHERE offer_id = row.record_id AND delete_after > statement_timestamp()) THEN
            RETURN QUERY SELECT row.id, row.record_id, row.seq, row.operation, row.schema_version, row.field,
              false, NULL::text, NULL::text, NULL::text, NULL::timestamptz, NULL::text;
            RETURN;
          END IF;
          RETURN QUERY SELECT row.id, row.record_id, row.seq, row.operation, row.schema_version, row.field,
            true, NULL::text, NULL::text, NULL::text, NULL::timestamptz, NULL::text;
          RETURN;
        END IF;
        IF EXISTS (SELECT 1 FROM participant_erasures WHERE participant_id = row.participant_id)
           OR EXISTS (SELECT 1 FROM foundry_outbox d WHERE d.record_id = row.record_id AND d.operation = 'delete') THEN
          RETURN QUERY SELECT row.id, row.record_id, row.seq, row.operation, row.schema_version, row.field,
            false, NULL::text, NULL::text, NULL::text, NULL::timestamptz, NULL::text;
          RETURN;
        END IF;
        RETURN QUERY
          SELECT row.id, row.record_id, row.seq, row.operation, row.schema_version, row.field,
            true, o.terms_version, o.recipient, o.purpose, c.delete_after, c.category
          FROM offers o
          JOIN contributions c ON c.offer_id = o.id
          WHERE o.id = row.record_id AND c.delete_after > statement_timestamp();
        IF NOT FOUND THEN
          RETURN QUERY SELECT row.id, row.record_id, row.seq, row.operation, row.schema_version, row.field,
            false, NULL::text, NULL::text, NULL::text, NULL::timestamptz, NULL::text;
        END IF;
      END;
      $$;

      -- Update retention sweep so expired contributions also emit Foundry tombstones atomically.
      -- Lock affected participants FOR KEY SHARE first to match erase_participant's lock order (participants -> contributions).
      CREATE OR REPLACE FUNCTION run_retention_sweep() RETURNS retention_sweeps
        LANGUAGE plpgsql SECURITY DEFINER ${path} AS $$
      DECLARE
        result retention_sweeps;
        cutoff timestamptz := statement_timestamp();
        locked_participants uuid[];
      BEGIN
        SELECT coalesce(array_agg(id ORDER BY id), '{}') INTO locked_participants
        FROM (
          SELECT p.id
          FROM participants p
          WHERE EXISTS (
            SELECT 1 FROM offers o
            JOIN contributions c ON c.offer_id = o.id
            WHERE o.participant_id = p.id AND c.delete_after <= cutoff
          )
          ORDER BY p.id
          FOR KEY SHARE OF p
        ) locked;

        WITH removed AS (
          DELETE FROM contributions c
          USING offers o
          WHERE c.offer_id = o.id
            AND o.participant_id = ANY(locked_participants)
            AND c.delete_after <= cutoff
          RETURNING c.offer_id, c.delete_after, o.participant_id, o.permitted_field
        ),
        superseded AS (
          UPDATE foundry_outbox f SET superseded_at = clock_timestamp()
          FROM removed r
          WHERE f.record_id = r.offer_id AND f.operation = 'upsert' AND f.sent_at IS NULL AND f.superseded_at IS NULL
        ),
        tombstones AS (
          INSERT INTO foundry_outbox (id, record_id, participant_id, seq, operation, schema_version, field)
          SELECT gen_random_uuid(), r.offer_id, r.participant_id,
            (SELECT coalesce(max(f.seq), 0) + 1 FROM foundry_outbox f WHERE f.record_id = r.offer_id),
            'delete', 'consumer-contribution-v1', r.permitted_field
          FROM removed r
          WHERE EXISTS (SELECT 1 FROM foundry_outbox f WHERE f.record_id = r.offer_id AND f.operation = 'upsert')
            AND NOT EXISTS (SELECT 1 FROM foundry_outbox f WHERE f.record_id = r.offer_id AND f.operation = 'delete')
        )
        INSERT INTO retention_sweeps (deleted, late, max_late_seconds)
        SELECT count(*),
          count(*) FILTER (WHERE delete_after <= cutoff - interval '2 hours'),
          coalesce(floor(extract(epoch FROM cutoff - min(delete_after))), 0)
        FROM removed
        RETURNING * INTO result;
        RETURN result;
      END;
      $$;

      -- Update whole-account erasure so every accepted offer gets a terminal Foundry tombstone atomically.
      CREATE OR REPLACE FUNCTION erase_participant(target uuid) RETURNS TABLE (
        erased_at timestamptz, contributions_deleted integer, offers_deleted integer,
        analytics_events_deleted integer, ledger_offers_retained integer, analytics_ids uuid[]
      ) LANGUAGE plpgsql SECURITY DEFINER ${path} AS $$
      DECLARE
        n_contributions integer; n_offers integer; n_events integer; n_retained integer; ids uuid[] := '{}';
        repeat boolean;
      BEGIN
        PERFORM 1 FROM source_purchases p JOIN offers o ON o.id = p.offer_id WHERE o.participant_id = target FOR UPDATE OF p;
        PERFORM 1 FROM participants WHERE id = target FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'participant not found' USING ERRCODE = 'P0002'; END IF;
        repeat := EXISTS (SELECT 1 FROM participant_erasures WHERE participant_id = target);
        PERFORM set_config('molterra.erasing_participant', target::text, true);
        IF NOT repeat THEN
          SELECT coalesce(array_agg(analytics_id ORDER BY analytics_id), '{}') INTO ids
            FROM offers WHERE participant_id = target;
        END IF;
        DELETE FROM consumer_sessions WHERE participant_id = target;
        DELETE FROM participant_identities WHERE participant_id = target;
        DELETE FROM source_links WHERE participant_id = target;
        DELETE FROM source_purchases p USING offers o WHERE p.offer_id = o.id AND o.participant_id = target;
        DELETE FROM offer_withdrawals w USING offers o WHERE w.offer_id = o.id AND o.participant_id = target;
        DELETE FROM analytics_outbox WHERE participant_id = target;
        GET DIAGNOSTICS n_events = ROW_COUNT;
        DELETE FROM contributions c USING offers o WHERE c.offer_id = o.id AND o.participant_id = target;
        GET DIAGNOSTICS n_contributions = ROW_COUNT;
        UPDATE foundry_outbox SET superseded_at = clock_timestamp()
          WHERE participant_id = target AND operation = 'upsert' AND sent_at IS NULL AND superseded_at IS NULL;
        INSERT INTO foundry_outbox (id, record_id, participant_id, seq, operation, schema_version, field)
        SELECT gen_random_uuid(), o.id, target,
          (SELECT coalesce(max(f.seq), 0) + 1 FROM foundry_outbox f WHERE f.record_id = o.id),
          'delete', 'consumer-contribution-v1', o.permitted_field
        FROM offers o
        JOIN offer_decisions d ON d.offer_id = o.id AND d.decision = 'accept'
        WHERE o.participant_id = target
          AND NOT EXISTS (SELECT 1 FROM foundry_outbox f WHERE f.record_id = o.id AND f.operation = 'delete');
        DELETE FROM offer_decisions d USING offers o WHERE d.offer_id = o.id AND o.participant_id = target
          AND NOT EXISTS (SELECT 1 FROM reward_transfers t WHERE t.offer_id = o.id);
        DELETE FROM offers o WHERE o.participant_id = target
          AND NOT EXISTS (SELECT 1 FROM reward_transfers t WHERE t.offer_id = o.id);
        GET DIAGNOSTICS n_offers = ROW_COUNT;
        IF NOT repeat THEN
          UPDATE offers SET source_event_id = gen_random_uuid(), analytics_id = gen_random_uuid()
            WHERE participant_id = target;
        END IF;
        SELECT count(*) INTO n_retained FROM offers WHERE participant_id = target;
        UPDATE participants SET analytics_enabled = false WHERE id = target AND analytics_enabled;
        INSERT INTO participant_erasures (participant_id) VALUES (target) ON CONFLICT DO NOTHING;
        PERFORM set_config('molterra.erasing_participant', '', true);
        RETURN QUERY SELECT e.erased_at, n_contributions, n_offers, n_events, n_retained, ids
          FROM participant_erasures e WHERE e.participant_id = target;
      END;
      $$;

      CREATE VIEW foundry_outbox_status AS
        SELECT
          count(*) FILTER (WHERE operation = 'upsert' AND sent_at IS NULL AND superseded_at IS NULL)::bigint AS pending_upserts,
          count(*) FILTER (WHERE operation = 'delete' AND sent_at IS NULL AND superseded_at IS NULL)::bigint AS pending_deletes,
          coalesce(floor(extract(epoch FROM statement_timestamp() - min(occurred_at)
            FILTER (WHERE sent_at IS NULL AND superseded_at IS NULL))), 0)::bigint AS oldest_pending_seconds,
          coalesce(floor(extract(epoch FROM statement_timestamp() - min(occurred_at)
            FILTER (WHERE operation = 'upsert' AND sent_at IS NULL AND superseded_at IS NULL))), 0)::bigint AS oldest_pending_upsert_seconds,
          coalesce(floor(extract(epoch FROM statement_timestamp() - min(occurred_at)
            FILTER (WHERE operation = 'delete' AND sent_at IS NULL AND superseded_at IS NULL))), 0)::bigint AS oldest_pending_delete_seconds,
          count(*) FILTER (WHERE last_error_code IS NOT NULL AND sent_at IS NULL AND superseded_at IS NULL)::bigint AS deferred_rows
        FROM foundry_outbox;

      REVOKE ALL ON FUNCTION read_foundry_sync_payload(uuid) FROM PUBLIC;
      GRANT USAGE ON SCHEMA ${s} TO ${foundrySync};
      GRANT INSERT ON foundry_outbox TO ${app};
      GRANT SELECT ON foundry_outbox, foundry_outbox_status TO ${foundrySync};
      GRANT UPDATE (sent_at, superseded_at, attempts, next_attempt_at, last_error_code) ON foundry_outbox TO ${foundrySync};
      GRANT EXECUTE ON FUNCTION read_foundry_sync_payload(uuid) TO ${foundrySync};
      GRANT SELECT (id, record_id, seq, operation, schema_version, field, occurred_at, sent_at, superseded_at,
        attempts, next_attempt_at, last_error_code) ON foundry_outbox TO ${reporting};
      GRANT SELECT ON foundry_outbox_status TO ${reporting};
    `.execute(db);
  },
};

// The service can consume one fresh challenge or reserve one delivery. It
// cannot read replay history, reset the budget or see the deletion queue.
const accountSafeguards: Migration = {
  async up(db) {
    const { schema } = await db.selectNoFrom(sql<string>`current_schema()`.as('schema')).executeTakeFirstOrThrow();
    const path = sql`SET search_path = ${sql.id(schema)}, pg_temp`;
    const app = sql.id(databaseRoles.app);
    const deletion = sql.id(databaseRoles.deletion);
    await sql`
      CREATE TABLE used_apple_challenges (
        digest text PRIMARY KEY CHECK (digest ~ '^[0-9a-f]{64}$'),
        expires_at timestamptz NOT NULL
      );
      CREATE INDEX used_apple_challenges_expiry ON used_apple_challenges(expires_at);
      CREATE FUNCTION consume_apple_challenge(challenge text) RETURNS boolean
        LANGUAGE plpgsql VOLATILE SECURITY DEFINER ${path} AS $$
        BEGIN
          DELETE FROM used_apple_challenges WHERE expires_at <= clock_timestamp();
          INSERT INTO used_apple_challenges VALUES (challenge, clock_timestamp() + interval '15 minutes')
            ON CONFLICT DO NOTHING;
          RETURN FOUND;
        END $$;
      CREATE TABLE sign_in_mail_budget (
        singleton boolean PRIMARY KEY CHECK (singleton),
        reservations timestamptz[] NOT NULL
      );
      INSERT INTO sign_in_mail_budget VALUES (true, '{}');
      CREATE FUNCTION reserve_sign_in_mail() RETURNS boolean
        LANGUAGE plpgsql VOLATILE SECURITY DEFINER ${path} AS $$
        DECLARE recent timestamptz[];
        BEGIN
          SELECT reservations INTO STRICT recent FROM sign_in_mail_budget WHERE singleton FOR UPDATE;
          recent := ARRAY(SELECT stamp FROM unnest(recent) stamp WHERE stamp > clock_timestamp() - interval '1 minute');
          IF cardinality(recent) >= 30 THEN RETURN false; END IF;
          UPDATE sign_in_mail_budget SET reservations = array_append(recent, clock_timestamp()) WHERE singleton;
          RETURN true;
        END $$;
      REVOKE ALL ON FUNCTION reserve_sign_in_mail(), consume_apple_challenge(text) FROM PUBLIC;
      GRANT EXECUTE ON FUNCTION reserve_sign_in_mail(), consume_apple_challenge(text) TO ${app};
      CREATE TABLE pending_analytics_erasure (
        analytics_id uuid PRIMARY KEY,
        queued_at timestamptz NOT NULL DEFAULT clock_timestamp()
      );
      GRANT SELECT, INSERT, DELETE ON pending_analytics_erasure TO ${deletion};
    `.execute(db);
  },
};

const foundryUpgrade: Migration = {
  async up(db) {
    const { schema } = await db.selectNoFrom(sql<string>`current_schema()`.as('schema')).executeTakeFirstOrThrow();
    const path = sql`SET search_path = ${sql.id(schema)}, pg_temp`;
    const sync = sql.id(databaseRoles.foundrySync);
    await sql`
      -- Claim the owner first, matching the erasure lock order. The worker gets
      -- an opaque participant key for this transaction, no participant grants.
      CREATE FUNCTION lock_due_foundry_owner() RETURNS uuid
        LANGUAGE sql VOLATILE SECURITY DEFINER ${path} AS $$
        SELECT p.id FROM participants p JOIN foundry_outbox f ON p.id = f.participant_id
        WHERE f.sent_at IS NULL AND f.superseded_at IS NULL AND f.next_attempt_at <= statement_timestamp()
        ORDER BY CASE WHEN f.operation = 'delete' THEN 0 ELSE 1 END, f.next_attempt_at, f.seq, f.id
        LIMIT 1 FOR UPDATE OF p SKIP LOCKED
      $$;
      REVOKE ALL ON FUNCTION lock_due_foundry_owner() FROM PUBLIC;
      GRANT EXECUTE ON FUNCTION lock_due_foundry_owner() TO ${sync};

      -- Repair only still-active grants under the exact original pilot terms.
      -- The insert guard requires the decision's original transaction. Only the
      -- schema owner in this locked, transactional migration may import older ones.
      LOCK TABLE participants IN SHARE MODE;
      LOCK TABLE foundry_outbox IN ACCESS EXCLUSIVE MODE;
      ALTER TABLE foundry_outbox DISABLE TRIGGER foundry_outbox_insert_guard;
      INSERT INTO foundry_outbox (id, record_id, participant_id, seq, operation, occurred_at)
        SELECT gen_random_uuid(), o.id, o.participant_id, 1, 'upsert', d.decided_at
        FROM offers o JOIN offer_decisions d ON d.offer_id = o.id
        JOIN contributions c ON c.offer_id = o.id
        WHERE d.decision = 'accept' AND c.delete_after > clock_timestamp()
          AND o.terms_version = 'purchase-category-v1' AND o.recipient = 'Molterra'
          AND o.purpose = 'First-party purchase category research'
          AND o.permitted_field = 'purchase_category' AND o.retention_days = 30
          AND NOT EXISTS (SELECT 1 FROM participant_erasures e WHERE e.participant_id = o.participant_id)
          AND NOT EXISTS (SELECT 1 FROM offer_withdrawals w WHERE w.offer_id = o.id)
          AND NOT EXISTS (SELECT 1 FROM foundry_outbox f WHERE f.record_id = o.id);
      ALTER TABLE foundry_outbox ENABLE TRIGGER foundry_outbox_insert_guard;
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
      '004_data_governance': governance,
      '005_checkout_alerts': checkoutAlerts,
      '005_email_sign_in': emailSignIn,
      '005_foundry_outbox': foundryOutbox,
      '006_account_setup': accountSetup,
      '007_account_safeguards': accountSafeguards,
      '008_foundry_upgrade': foundryUpgrade,
    }) },
  });
  const { error } = await migrator.migrateToLatest();
  if (error) throw error;
}
