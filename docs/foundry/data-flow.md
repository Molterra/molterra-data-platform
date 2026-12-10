# Data flow: Postgres to Foundry

Status: **proposed**. The [study-scoped projection](participant-graph.md) replaces the earlier proposal to send a consumer-wide participant identifier. The tables and worker needed for this projection are future work.

## Direction and trigger

We push; Foundry does not pull from our database.

1. When the API commits an accepted decision, the same transaction writes an outbox reference naming the study-scoped grant and contribution.
2. The `foundry-sync` worker (TypeScript, `packages/foundry-sync`) reads due outbox rows, rechecks that the grant is valid, unexpired and authorized for linkage within this study, and publishes the record to a Foundry stream with the Streams API (`publishRecords`, scope `api:streams-write`). It retries with the same record ID until Foundry accepts, then marks the row sent.
3. Foundry pipelines turn the stream into marked datasets that back the ontology objects.

We chose push over Foundry's PostgreSQL Data Connection sync because push lets us send only consented, field-scoped rows, keeps the database closed to inbound connections, and reuses the outbox pattern already used for analytics. Data Connection remains an option for aggregate, non-participant tables. [ADR 0003](../adr/0003-postgres-operational-foundry-ontology.md) · [Data Connection](https://www.palantir.com/docs/foundry/data-connection/set-up-sync)

## What every record carries

| Field | Why |
| --- | --- |
| `recordId` | Idempotent retries |
| `studyId`, `studyParticipantId` | Membership authorized for one study. The account-to-study identity mapping stays in Postgres. |
| `grantId`, `termsVersion` | Proves which consent covers the record |
| `purpose`, `recipient` | Drives purpose-based access and markings in Foundry |
| `acceptedAt`, `retainUntil` | Date of the approved response and the deadline for removing access |
| `schemaVersion`, `valueOrigin` | Selects the projection format and identifies the documented value-collection method |
| Accepted field(s) only | For the pilot, `purchase_category` |

## Deletion and withdrawal

| Event | Postgres | Foundry |
| --- | --- | --- |
| Retention ends | Hourly sweep deletes the field | Deletion policy keyed on `retainUntil`, applied through lineage *(needs stack)* |
| Participant erases account | Whole-account erasure | Worker publishes a tombstone for every grant; pipeline removes the rows and lineage-aware deletion reaches derived data |
| Grant revoked, later feature | Grant marked revoked | Tombstone, same path |

Deletion in Foundry is a process: access is removed first and hard deletion follows the configured policy. The privacy register will record the time from tombstone to hard deletion once we can measure it on a stack. [Designing for deletion](https://www.palantir.com/designing-for-deletion/)

## Failure behaviour

- Foundry being unavailable never blocks a participant decision or credit. The outbox backs up and the worker alerts on the oldest unsent row.
- The worker persists each deletion until acknowledged. A stored deletion watermark prevents a delayed or replayed upsert from recreating the erased observation. Account erasure captures all applicable scoped tombstones before the identity bridge is removed.

## Testing

Unit and database tests use the ontology-as-code mock server and a stub stream endpoint. They assert that only consented fields leave Postgres, that retries do not duplicate, and that erasure produces tombstones. Live tests against a development stack come after access is set up.
