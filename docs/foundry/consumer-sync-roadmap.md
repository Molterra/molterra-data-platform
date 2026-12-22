# Consumer-to-Foundry sync: workflow and roadmap

Status: design and implementation roadmap, not a live integration. This extends [ontology.md](ontology.md), [data-flow.md](data-flow.md), and [access.md](access.md); it does not replace their consent boundaries.
                                                                                                                                                                                  
## Observed baseline (2026-12-22)
                                                                                                                                                                                  
The Foundry tenant is reachable and the `molterra-consumer-dev` project contains a synthetic stream dataset. Its History showed no associated streaming jobs and its preview showed no rows. The project's Pipelines folder was empty; Object Explorer showed no object types. A pinned GitHub link is not repository sync. A `consumer-sync-dev` confidential client exists, but resource sharing and effective access have not been verified. Draft PR #31 reports a local synthetic rehearsal; hosted stream write, AIP invocation and physical-deletion measurement remain unverified. Do not treat the pilot as production-ready.

  The current repository ADR uses Postgres as the transaction engine and sends committed records to Foundry. The request is for Foundry to be the database; explicitly resolve the system-of-record, transactional guarantees, recovery and migration decision before changing that architecture. Until approved and demonstrated, retain the existing ADR and do not claim Foundry is the authoritative transactional store.

  ## End-to-end contract

  1. Accept a consumer data point only through a validated source and an active, versioned grant covering that field, recipient, purpose and retention window. Resolve the consumer to the existing opaque participant ID in the trusted service; never use names, Core IDs, tokens, raw receipts or provider IDs in Foundry. Unresolved identity, unknown schema or missing/expired/revoked consent fails closed and is quarantined without exposing the value to downstream users.
  2. In the authoritative transaction, persist the accepted contribution and a durable outbox event atomically. Include stable event and contribution IDs, participant and grant IDs, source, schema version, event and commit times, operation, allowed field/value, retention deadline and ordering/version metadata. Minimize payloads to the accepted terms. Do not publish before commit.
  3. A server-side worker rechecks current consent and retention immediately before publishing. Use least-privilege credentials stored in a host secret store, not the app or repository. Publish to isolated dev/prod streams with bounded retry and backoff; record attempts, acknowledgement and a dead-letter reason without logging values. Reconcile source commits, outbox, stream and materialized views. Replays must be idempotent and handle duplicates, late or out-of-order events and uncertain acknowledgements.
  4. Foundry validates the envelope, deduplicates by stable event ID/version, rejects orphan or unauthorized records, and materializes only current, consent-valid contributions. Each accepted point links to exactly one grant and, through it, exactly one participant. A participant view groups only that participant's permitted contributions. No cross-user joins by identity or unrestricted consumer-wide view.
  5. Revocation, expiry and deletion are first-class events. Stop new publishing and serving immediately; propagate tombstones to raw, derived and ontology-backed layers, including replay and backfill paths. Record a non-sensitive audit trail and verify deletion through every retained copy, with explicit retention and backup exceptions. A late upsert must not resurrect deleted or revoked data.
6. Reads enforce participant, purpose and marking restrictions independently of ingestion. Access and use are audited; aggregate or research outputs require the applicable grant and separate disclosure controls. AIP is read-only and gated by the same policy, never a bypass.

## Ontology contract

Use the existing proposed types and API names rather than an unrelated parallel model. `Participant(participantId)` is pseudonymous. `Source(sourceId)` identifies a source class. `ConsentTerms(termsId)` defines the versioned field, recipient, purpose and retention. `Offer(offerId)` links a participant, source and terms. `ConsentGrant(grantId)` records the accepted decision, expiry and revocation. `Contribution(contributionId)` holds the allowed field/value and retention deadline.

Cardinalities: Participant 1:N Offer; Offer N:1 ConsentTerms and N:1 Source; Offer 1:0..1 ConsentGrant; ConsentGrant 1:N Contribution. Every Contribution has exactly one grant and resolves through it to exactly one Participant. Reject malformed, orphaned, mismatched-participant or unauthorized links rather than guessing identity. IDs are stable opaque keys, not display names. Preserve event provenance and version separately from the current-state objects.

## Delivery gates

Phase 1 — agree ownership and architecture: decide the authoritative database and transactional boundary; inventory schemas, lawful purposes, data minimization, retention, deletion targets and environment owners. Reconcile PR #31 with current tenant state. No real data yet.

Phase 2 — synthetic dev: provision only the required scoped resources after approval; define versioned contracts and pipeline/ontology resources in repository-managed artifacts where supported. Implement the outbox, worker, validation, deduplication, tombstones and reconciliation. Test two participants and prove no cross-user leakage, absent/expired/revoked grants, duplicate/reordered delivery, retries, crash recovery and late upsert after deletion.

Phase 3 — hosted evidence: verify scoped client access, a synthetic stream write and acknowledgement, materialization and per-user read, then revoke/delete and measure propagation through all layers. Capture resource IDs, versions, timestamps, test results and reconciliation counts without secrets or consumer values. Resolve failures before promotion.

Phase 4 — production readiness: separate prod resources and identities, approved markings/purposes and least privilege, secret rotation, monitoring, lag/error/deletion SLOs, alerts, runbooks, backup/restore and incident ownership. Review privacy and access with the responsible owners. Promote a reviewed, versioned change; begin with a limited authorized cohort only after all gates pass.

## Repository and operations

Treat the repository as the source for contracts, transforms, tests and migration history, not as storage for credentials or consumer data. Use reviewed branches and CI; pin environment-specific resource references outside source control. Verify an actual build/promotion path between the repository and Foundry, including rollback and drift detection. A web link alone does not sync code. Monitor outbox age, publish failures, stream lag, rejected/orphan events, reconciliation differences and deletion completion; alert an owner and pause serving when invariants fail.


## Linkage and hosted-deletion gates

The participant association above is conditional on a separate, active same-purpose linkage consent. Without it, keep contributions isolated by grant and do not project a shared Participant. Use a random, purpose-scoped key only within that consent epoch; prohibit cross-purpose correlation. Withdrawing linkage unlinks every affected grant and retires the key. Re-consent uses a new, non-reused key and must not relink older records automatically. Grant revocation is distinct and removes only that grant. Test concurrent writes, stale retries and both withdrawal and re-consent paths.

Foundry Object Storage v2 applies the most recent stream update, so prove per-key ordering or a durable, fail-closed version-aware projection before indexing. Pipeline Builder state expiry must not allow stale events or replay to resurrect revoked state. Local tombstone tests do not establish hosted behavior.

Streaming-object retention windows are best effort, not a timed erasure guarantee. Demonstrate deletion and retention across raw streams and history, materialized datasets, ontology indexes, logs and backups before real consumer data. See [streaming state expiry](https://www.palantir.com/docs/foundry/building-pipelines/streaming-stateful-transforms/#state-expiry) and [indexing FAQ](https://www.palantir.com/docs/foundry/object-indexing/faq/). This roadmap does not assert that these gates have passed.


## Foundry-authoritative candidate

The requested target is Foundry as the database, not merely a downstream copy. The current Postgres/outbox pilot is a synthetic rehearsal and does not satisfy that target. A candidate is an action-backed Ontology on OSv2 with a trusted service invoking versioned actions for consent, contributions, linkage and deletion; keep identity resolution outside Foundry and store only purpose-scoped opaque keys. This is a proposed design, not a deployed or validated system of record.

Before migration, prove with synthetic concurrent tests that acceptance, idempotency and consent state change atomically and that withdrawal fences every read and write, including retries, recovery and re-consent. Foundry actions apply Ontology edits in one transaction, but external side effects are excluded and snapshot isolation need not detect changes to read-only dependencies. Design and test a shared guard or equivalent concurrency control rather than assuming a consent lookup alone is safe. See [consistency guarantees](https://www.palantir.com/docs/foundry/action-types/consistency-guarantees/).

A single action submission is limited to 10,000 objects and 50 object types. For larger withdrawals, first establish a durable fail-closed fence, then chunk, reconcile and verify completion without exposing unfenced records. Prove physical erasure across all storage, history, indexes, logs and backups; logical unlinking is not erasure. See [action limits](https://www.palantir.com/docs/foundry/action-types/scale-property-limits/).

Version the Ontology and actions, client contract, migrations and tests in the repository, and prove a reviewed build, deployment, rollback and drift-detection path into an isolated dev environment. A pinned link or a GitHub metadata connector is not source-code sync. Validate recovery, throughput, access and deletion evidence, then explicitly migrate and reconcile before changing the existing ADR or routing real consumer data. No such sync or migration is established yet.
