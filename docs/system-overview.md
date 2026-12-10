# System overview

Molterra's consumer product has four layers. Each has one job, and the boundaries between them are the main privacy controls.

```
 Molterra iPhone app (SwiftUI, ios/)
        |  HTTPS, Core sign-in exchanged for a short consumer session
        v
 Consumer API + workers (TypeScript, this repo)  <---  signed references from merchant-operated adapters
        |  same transaction
        v
 Consumer Postgres  ---- outbox ---->  foundry-sync worker (TypeScript)
   consent, offers,                         |  Foundry Streams push, service credentials
   credits ledger,                          v
   sessions, erasure              Palantir Foundry
                                    datasets (marked)  ->  Ontology objects, links, actions
                                                             |
                                                         AIP Logic / Agents
                                                             |
                                       results read back by the API through the OSDK
```

| Layer | Technology | System of record for | Never holds |
| --- | --- | --- | --- |
| iPhone app | SwiftUI, XcodeGen | Nothing; displays server state | Foundry, database or partner credentials |
| Consumer API and workers | TypeScript on Node 24 | Business rules: offers, decisions, credits, intake, retention | Core's database or Core server secrets |
| Consumer Postgres | PostgreSQL 16 | Consent decisions, issued terms, ledger, sessions, intake dedupe | Receipts, amounts, merchant names |
| Foundry and AIP | Palantir Foundry, Ontology, AIP | The research ontology and everything analytical derived from consented records | Anything outside accepted consent terms; direct traffic from the app |

## Why the split looks like this

- **Consent and money need a transaction.** Accepting an offer writes the decision, the field and the credit atomically, with replay protection. That belongs in the operational database. [ADR 0003](adr/0003-postgres-operational-foundry-ontology.md)
- **Research, governance and AI need an ontology.** Foundry gives typed objects, purpose-based access, markings that follow derived data, lineage-aware deletion and AIP over governed data. [Why Foundry](foundry/README.md)
- **The app talks only to our API.** Foundry credentials stay server-side, and the API stays the single place consent is enforced. [ADR 0005](adr/0005-app-never-calls-foundry.md)
- **Identity comes from Core.** The app signs in with Core; the API verifies that sign-in through Core's API and issues a 15-minute consumer session. [ADR 0002](adr/0002-core-sign-in.md)

## Repository layout

Current layout and the target after the restructure step in the [roadmap](roadmap.md):

| Target path | Today | Owns |
| --- | --- | --- |
| `ios/` | `ios/` | SwiftUI app; stays at the root for Xcode and native CI |
| `apps/api/` | `apps/api/` | Consumer API, Core sign-in, inbox, decisions |
| `apps/merchant/` | `apps/merchant/square.ts` | Merchant-operated Square webhook verification, filtering and signed reference delivery |
| `apps/intake/` | `apps/api/sources.ts`, `packages/sources/` | Molterra intake for projected merchant events, backed by the consumer store |
| `apps/mobile-prototype/` | `apps/mobile/` | Expo prototype, offline preview only |
| `packages/contracts/` | `packages/contracts/` | Shared types and consent terms |
| `packages/db/` | `packages/db/` | Postgres migrations and store |
| `packages/analytics/` | `packages/analytics/` | Content-free PostHog delivery |
| `packages/foundry-sync/` | not yet | Outbox to Foundry publisher, deletion tombstones |
| `packages/ontology/` | not yet | Ontology as code and the generated OSDK |
| `docs/` | `docs/` | Product, architecture, Foundry, decisions, runbooks |
