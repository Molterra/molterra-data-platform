# AGENTS.md — rules for agents working in this repo

Applies to Devin, Codex, Claude Code and humans. Read [README.md](README.md) and
[docs/architecture.md](docs/architecture.md) before changing behaviour; the pilot
milestones there define the order of work.

## Product rules

- **Consent scopes every datum.** A participant sees field, recipient, purpose,
  retention, expiry and reward before approving. Only fields named in the accepted
  terms (`pilotTerms.fields`, currently `purchase_category`) may be stored. Do not
  add a column, payload field or log line that carries receipts, amounts, merchant
  names, health readings or other purchase payloads.
- **Sources filter before Molterra receives anything.** Intake accepts an opaque
  event reference only; ineligible events are discarded at the source adapter.
- **Excluded sources** (see [docs/ios-sources.md](docs/ios-sources.md)): HealthKit
  and WHOOP data are never offered to third parties; FinanceKit is out of pilot scope.
- **Money is a ledger, not a counter.** Credits are balanced transfers committed in
  the same transaction as the decision. Retries and replays never issue a second
  credit. External payouts need an idempotency key per intent and reconciliation.
- **Analytics stays content-free.** Events carry only name, event ID, offer-scoped
  analytics ID and timestamp; analytics consent is optional and never gates payout.
- **Rewards in TestFlight are simulated** (App Review §2.2).
- **Foundry receives consented records only.** Postgres owns consent and money;
  Foundry owns the ontology and analysis ([docs/foundry](docs/foundry/README.md)).
  Sync only accepted fields with their grant, purpose and retention; erasure must
  reach Foundry too. Foundry credentials stay server-side; the app never calls Foundry.

## Engineering rules

- Branch and PR; never push to `main`. Devin uses `devin/`, Codex `codex/`, Claude `claude/`.
- Migrations in `packages/db/migrations.ts` are append-only: add a new migration,
  never edit an applied one.
- DB tests need a real PostgreSQL 16 via `DATABASE_URL`; a missing connection fails
  the suite. Say which database a reported test run used.
- Secrets come from the environment only. Mobile bundles hold public settings only.
- **Separate iPhone identities, one TypeScript backend.** Use the SwiftUI
  `MolterraConsumer` scheme for Molterra Data. Keep `MolterraStore` reserved for
  Meeting Notes. The Expo app is a prototype. All consumer
  server code (offers, consent, credits, source intake, retention) lives in this
  repo's TypeScript service and its own PostgreSQL. Participants sign in through
  Core's API; this service verifies that sign-in and never reads Core's database
  or holds Core's server secrets.
- CI (`.github/workflows/foundation.yml`) runs typecheck, migrate, tests and the iOS
  bundle export; run the same locally before pushing (see the
  `testing-consumer-platform` skill).
