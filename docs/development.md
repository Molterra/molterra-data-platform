# Development environments

Use PostgreSQL 16 and Node 24.12 or later for the data platform. For local tests and the simulator, create a disposable database you own. The scripts read configuration only from the environment. Keep database URLs and provider keys in the host's secret store or an ignored, permission-restricted local env file. Mobile bundles may contain only public settings.

## Local Postgres

With PostgreSQL running on your machine, a local login that can create databases can run the following. Adjust the port and role to match your installation.

```sh
createdb molterra_consumer_dev
export DATABASE_URL=postgresql://localhost/molterra_consumer_dev
npm ci
npm run db:migrate
npm run typecheck
npm test
```

Migration `004_data_governance` creates cluster-wide group roles, so the first migration on a cluster needs a login with `CREATEROLE` (the default local superuser has it). Otherwise it stops with a hint.

Database tests create private schemas, run the actual migrations and remove those schemas after the assertions. A missing connection fails the suite. API tests stand in for Core with a local verifier. `npm run offer:synthetic -- <core-user-uuid>` places a synthetic offer in a local account's inbox. No real account or payout credential is required.

## Hosted development database

Use the dedicated Vercel project **molterra-consumer-dev**, a Neon Free database in US East (Northern Virginia), and the Vercel Development environment. Keep preview deployments, production credentials and the Molterra Core database independent. The project container was created at setup. Neon requires the team account holder to accept its Marketplace terms before the first database can be provisioned. Check existing resources before retrying. [Development project](https://vercel.com/arjun-mathur-s-projects/molterra-consumer-dev) · [Neon Marketplace terms flow](https://vercel.com/arjun-mathur-s-projects/~/integrations/accept-terms/neon?source=cli) · [Vercel CLI integration](https://vercel.com/docs/cli/integration)

With the CLI linked to that development project, the initial provisioning command for CLI 65.14 is:

```sh
vercel integration add neon --billing-plan free_v3 --name molterra-consumer-dev --meta region=iad1 --meta auth=false --environment development --no-claim --no-env-pull
```

Pull **development** variables to a private ignored file. Run migrations with the direct connection if provided, and the pooled connection for application traffic. First verify the env file came from the dedicated project. Keep it outside the mobile workspace. A successful second migration should report the same migration history. Use a new migration for subsequent changes. For the initial local and hosted schema there are no partner credentials, participants, or payment accounts to import.

```sh
umask 077
vercel env pull .env.consumer.local --environment=development
node --env-file=.env.consumer.local scripts/database.ts migrate
```

## Operations before live use

Implement identifier and backup retention, a verified deletion and access request flow, and a backup restore drill before admitting real participants. Offer and ledger history is immutable to ordinary updates and deletes. The governance controls below are in the schema and tested. Enabling them needs the hosted database. [Register](privacy-security-register.md#tested-in-the-prototype)

### Database roles

Migration `002_data_governance` creates three `NOLOGIN` group roles without administrative attributes. Create one login per service or person and grant it exactly one role. Never let the service, sweep or reporting logins own tables.

| Login | Role | May do |
| --- | --- | --- |
| Migrations | Owns the schema; `CREATEROLE`, not superuser | Run `npm run db:migrate` during deploys only; the API does not migrate at startup |
| API, Square intake and analytics dispatcher | `molterra_consumer_app` | Link Core sign-ins and Square subjects, open and close sessions, record source deliveries, purchases, refunds and health counts, create offers, decisions, categories and credits, read credits, and deliver or revoke analytics. It cannot read categories, rewrite history, delete fields or run DDL. |
| Retention sweep and erasure | `molterra_consumer_deletion` | Run the sweep, delete expired sessions and week-old delivery digests, run erasure and read the overdue status |
| Reporting and access requests | `molterra_consumer_reporting` | Read offer terms without merchant or analytics links, decisions, withdrawals, the ledger, sweeps, erasures, source health and purchase timing, and the access log; read categories only through `read_contributions` |

```sql
CREATE ROLE consumer_api LOGIN PASSWORD '…' IN ROLE molterra_consumer_app;
```

Every later migration that adds a table must grant it explicitly and add it to `relationPolicies` in `packages/db/governance.test.ts`; the test fails on an undeclared relation or privilege.

### Retention sweep

`npm run db:retention` deletes due categories, records the run in `retention_sweeps` and exits non-zero if a field is more than two hours past due, if the sweep deleted fields more than two hours late, or if no sweep ran in the last two hours. Output contains counts and ages only. `npm run db:retention-status` performs the same checks without deleting.

The workflow `.github/workflows/retention.yml` runs it hourly. To enable it, create the `consumer-retention` environment with secret `CONSUMER_RETENTION_DATABASE_URL` for a `molterra_consumer_deletion` login, then set the repository variable `CONSUMER_RETENTION_SWEEP=enabled`. A failed run notifies through GitHub's workflow failure email. Route it to the named responder from OPEN-06.

### Whole-account erasure

After the participant's identity and request are verified, run `npm run db:erase -- <participant-id>` as the deletion login. It is idempotent and serializes with offers and decisions for that participant. It deletes the Core sign-in link, sessions, Square links, Square purchase digests and refund withdrawals for its offers, every category, every analytics outbox row and every unpaid offer and decision. A later sign-in with the same Core account starts a new participant. It replaces the merchant event reference and analytics ID on paid offers and turns analytics off. It then records the erasure, which blocks new offers, decisions, analytics, sessions and source links for that participant ID. The first run prints every original offer-scoped analytics ID, since an event can reach PostHog without being marked sent. Delete those distinct IDs in the consumer PostHog project; unknown IDs are harmless. A repeat run changes nothing and prints none. What stays and why is listed in the [register](privacy-security-register.md#what-erasure-keeps).

### Contribution access log

The reporting role reads categories only through `read_contributions(purpose, participant)` with a purpose of `participant_access_request` (one participant), `pilot_research` or `security_investigation`. It returns only fields still inside their retention period. Each call appends the login, active role, purpose, participant filter and row count to `contribution_access_log`. It never logs the category. It also writes a `LOG` line to the PostgreSQL server log, which survives if the reader rolls back the transaction. The service's replay check uses `accepted_category_differs`, which returns only whether a replayed category differs. Because there are four categories, a caller that can replay could infer the stored one; the service wrote that value itself. The product owner accepted this residual and kept the check, so a replay that names a different category is still refused as already accepted. A trigger accepts a category only in the transaction that records its acceptance, so no login can restore a swept or erased field.

Run `npm run analytics:dispatch` only with the dedicated consumer project's ingestion key. It processes at most 100 due events per run and defers failures with bounded backoff. A crash after PostHog accepts an event can cause a replay with the same UUID. Check counts against the local outbox. The stage has no scheduled workers. [Dashboard and metric definitions](analytics.md)

## In-app analytics cleanup

In-app account deletion revokes access and queues the original offer-scoped distinct IDs atomically. The privacy operator must check this queue daily and before closing erasure requests. With the deletion login in a protected session, run `SELECT analytics_id, queued_at FROM pending_analytics_erasure ORDER BY queued_at`. Keep the results out of logs and tickets. Request deletion for each ID in the consumer PostHog project. After confirming removal or absence, use a bound UUID parameter to run `DELETE FROM pending_analytics_erasure WHERE analytics_id = $1` for that ID only. Leave failed or unverified entries queued and escalate any overdue deletions. Running the participant erasure command again cannot reconstruct the original IDs.
