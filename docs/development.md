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

Database tests create private schemas, run the actual migrations and remove those schemas after the assertions. A missing connection fails the suite. The simulator API accepts a local PostgreSQL host or absolute Unix socket directory. For a fresh fixture, restart the simulator API. Each process creates a fresh synthetic offer. No real account or payout credential is required.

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

Run the field-retention command at least hourly and surface the count and age of overdue rows. Implement deletion requests, access logging, least-privilege roles, retention of identifiers and backups, and a backup restore drill before admitting real participants. Offer and ledger history is immutable to ordinary updates and deletes. The current erasure command removes the accepted category once due. It does not implement whole-account erasure.

Run `npm run analytics:dispatch` only with the dedicated consumer project's ingestion key. It processes at most 100 due events per run and defers failures with bounded backoff. A crash after PostHog accepts an event can cause a replay with the same UUID. Check counts against the local outbox. The stage has no scheduled workers. [Dashboard and metric definitions](analytics.md)
