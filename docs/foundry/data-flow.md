# Data flow: Postgres to Foundry

The [runnable synthetic pilot](pilot.md) uses one grant-scoped key and an explicit replay driver. It sends no participant key. The production outbox and linked model described below are proposals that require additional consent and access controls.

## Direction and trigger

We push; Foundry does not pull from our database.

1. When the API commits an accepted decision, the same transaction writes an outbox row naming the grant and contribution.
2. The `foundry-sync` worker (TypeScript, `packages/foundry-sync`) reads due outbox rows, rechecks that the grant is still valid and unexpired, and publishes the record to a Foundry stream with the Streams API (`publishRecords`, scope `api:streams-write`). It retries with the same record ID until Foundry accepts, then marks the row sent.
3. Foundry pipelines turn the stream into marked datasets that back the ontology objects.

We chose push over Foundry's PostgreSQL Data Connection sync because push lets us send only consented, field-scoped rows, keeps the database closed to inbound connections, and reuses the outbox pattern already used for analytics. Data Connection remains an option for aggregate, non-participant tables. [ADR 0003](../adr/0003-postgres-operational-foundry-ontology.md) · [Data Connection](https://www.palantir.com/docs/foundry/data-connection/set-up-sync)

## What every record carries

| Field | Why |
| --- | --- |
| `recordId` | Idempotent retries |
| `participantId` | Consumer UUID; never a Core or merchant identifier |
| `grantId`, `termsVersion` | Proves which consent covers the record |
| `purpose`, `recipient` | Drives purpose-based access and markings in Foundry |
| `retainUntil` | Drives the Foundry deletion policy |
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
- A tombstone is never dropped. The worker retries it before any newer record for the same participant.

## Testing

The pilot suite uses real PostgreSQL 16 for consent, erasure and replay. HTTP contract tests exercise stream publication, indexed readback and the AIP query. The hosted command also verifies these operations against the configured development project. [Run the pilot](pilot.md)
