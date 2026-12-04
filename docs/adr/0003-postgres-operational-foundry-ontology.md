# 0003. Postgres for consent and money; Foundry for the ontology and analysis

- Status: Proposed
- Date: 2026-12-01
- Deciders: Arjun Mathur

## Context

Molterra will use Palantir Foundry and AIP as its ontology platform. The product also needs per-request transactions: an acceptance writes the decision, the field and the credit together, and replays never issue a second credit.

## Decision

The consumer Postgres remains the system of record for issued terms, decisions, credits, sessions and intake deduplication. Foundry is the system of record for the ontology and everything analytical. Consented records flow one way, Postgres to Foundry, pushed by a TypeScript worker from a transactional outbox to Foundry streams. Deletions follow as tombstones. [Data flow](../foundry/data-flow.md)

## Consequences

- Participant requests never wait on Foundry; a Foundry outage only delays sync.
- Only consented, field-scoped records leave our database.
- We build and monitor one sync worker, and erasure must reach both systems.
- Record shapes are shared through `packages/contracts`.

## Alternatives considered

- Foundry as the only database: participant-facing writes and ledger invariants would depend on Foundry action latency and availability.
- Foundry pulling from Postgres with Data Connection: needs inbound database access and copies whole tables before filtering. Kept as an option for aggregate tables.
