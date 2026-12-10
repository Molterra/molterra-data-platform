# From a consumer decision to a Foundry object

The source adapter, consumer API, Postgres decision and credit, and Postgres retention and erasure **exist today**. The Foundry outbox and worker, streams, pipelines, ontology objects, and handoff to AIP **are proposed**. The first integration target is a synthetic development stack. The examples below use the pilot's real request and terms shapes with invented identifiers and times. [Pilot terms](../../packages/contracts/demo.ts) · [Implementation milestones](../roadmap.md)

## Follow one submission

On December 2 a participant approves the category `groceries` for Molterra's first-party purchase category research. They earn a simulated USD 0.25 credit as soon as the API commits the acceptance. A researcher can use that category only while the accepted field is eligible and the Foundry projection is current.

```mermaid
sequenceDiagram
    participant S as Source adapter
    participant P as Participant
    participant A as Consumer<br/>API
    participant D as Consumer<br/>Postgres
    participant W as Sync worker<br/>(planned)
    participant F as Foundry<br/>streams
    participant O as Pipeline and<br/>Ontology
    S->>D: Issue offer from opaque reference
    P->>A: Read own inbox
    A-->>P: Show quoted terms
    P->>A: Accept groceries
    A->>D: Commit decision, field,<br/>transfer and planned outbox
    D-->>A: Commit succeeds
    A-->>P: Accepted offer
    W->>D: Claim event and<br/>recheck grant
    W->>F: Publish accepted field<br/>and grant
    F-->>W: Batch accepted
    F->>O: Build current datasets
    O->>O: Index both objects<br/>and resolve link
```

1. **Issue the quote.** The synthetic path issues an offer with an opaque event UUID. The Square implementation verifies signed events at its adapter, checks completion and receipt readiness, and produces keyed references. The store matches an enrolled participant, deduplicates the purchase, and issues an offer. The source event supplies the opportunity to ask. The participant supplies the category. For a live merchant the filtering boundary belongs at the source, before purchase details reach Molterra's consumer service. [Square adapter](../../packages/sources/square.ts) · [Intake outcomes](../square-intake.md) · [Store integration](../../packages/db/sources.ts)
2. **Present the terms.** In the target iPhone flow, a Core-verified consumer session gives access to this participant's inbox. The quote names `purchase_category`, recipient `Molterra`, purpose `First-party purchase category research`, 30-day retention, offer expiry and simulated reward. The participant can review their selected value before accepting. The API's offer-expiry timestamp is the last opportunity to decide. [Consumer API](../consumer-api.md) · [Pilot architecture](../architecture.md)
3. **Commit the decision.** At `2026-12-02T12:00:00Z`, the participant sends the request below for a still-pending offer. The service resolves the participant from the session, locks the participant row, checks ownership, any previous decision, withdrawal and expiry, and inserts the decision, field and balanced transfer in one database transaction. The accepted field's separate retention clock starts at the decision. [HTTP handler](../../apps/api/server.ts) · [decideOffer](../../packages/db/index.ts)

```http
POST /v1/offers/00000000-0000-4000-8000-000000000001/decision
Authorization: Bearer <consumer-session>
Content-Type: application/json

{"decision":"accept","category":"groceries"}
```

| Current row | Result for this example |
| --- | --- |
| `offer_decisions` | One row keyed by the offer UUID, with decision `accept` and the decision time. |
| `contributions` | One row for that offer, `category = groceries`, `delete_after = 2027-01-01T12:00:00Z`. |
| `reward_transfers` | One USD 25-cent transfer from `molterra_reward_pool` to the participant's credit account. |
| `analytics_outbox` | With analytics enabled, content-free `offer_accepted` and `reward_credited` events. With analytics off, zero events and the same credit. |

The planned change to this transaction is one unique outbound work item for an accepted grant. It contains a stable event ID, operation, grant reference and delivery state. The category stays in its retention-managed row until the worker projects it for delivery. Keeping the new outbox separate from optional analytics preserves each consent choice. Repeating the original decision takes the existing replay path. A decline, a withdrawn or expired offer, a failed transaction, or an attempt against another participant's offer produces zero research upserts. [Schema and grants](../../packages/db/migrations.ts) · [Decision and replay tests](../../packages/db/store.test.ts)

## What the worker may publish

The worker will claim committed work with a bounded lease. Immediately before **every** publish attempt it will invoke a proposed per-grant projection, limited to that outbox item. This needs an append-only migration and a dedicated, audited database read privilege. Today the app role can insert categories and the reporting role can run a logged reporting function. Give the worker permission to request one scoped projection per leased item. The projection checks the issued terms on the offer, accepted decision, retained field, participant erasure state and current database time. An unmapped terms version, recipient, purpose or field fails closed. If the category has expired or been erased, dispatch the terminal deletion work for the grant. In reconciliation, mark the original work item superseded only after the terminal event is accounted for. [Existing role and read controls](../../packages/db/migrations.ts) · [Role tests](../../packages/db/governance.test.ts)

| Proposed accepted record | Source and meaning |
| --- | --- |
| `recordId` | UUID assigned once to the outbox event and reused for every delivery attempt. |
| `grantId` | `offer_decisions.offer_id` for the accepted decision. The database has one decision per offer. |
| `contributionId` | Deterministic string `<grantId>/purchase_category`, unique for this grant and field. |
| `participantId` | `offers.participant_id`, the internal consumer UUID. Restricted processing uses it for distinct-participant counts. |
| `termsVersion`, `recipient`, `purpose`, `field` | `offers.terms_version`, `recipient`, `purpose`, `permitted_field`. Each must match the supported issued terms. |
| `decidedAt`, `retainUntil` | `offer_decisions.decided_at`, `contributions.delete_after`, both UTC instants. The stored deadline governs late delivery, reindex and replay. |
| `purchase_category` | The sole contributed value, from `contributions.category`. Its allowed vocabulary is `groceries`, `transport`, `dining` or `other`. |

### Example accepted record

This example uses a dedicated, schema-checked accepted-record stream. The strings below are the proposed wire representation of UTC times. The transform casts them to timestamps and rejects malformed values. The opaque grant reference is shared by the acceptance and deletion paths.

```json
{
  "records": [{
    "recordId": "00000000-0000-4000-8000-000000000201",
    "grantId": "00000000-0000-4000-8000-000000000001",
    "contributionId": "00000000-0000-4000-8000-000000000001/purchase_category",
    "participantId": "00000000-0000-4000-8000-000000000101",
    "termsVersion": "purchase-category-v1",
    "recipient": "Molterra",
    "purpose": "First-party purchase category research",
    "field": "purchase_category",
    "decidedAt": "2026-12-02T12:00:00Z",
    "retainUntil": "2027-01-01T12:00:00Z",
    "purchase_category": "groceries"
  }]
}
```

The server-side worker will call `POST /api/v2/highScale/streams/datasets/{datasetRid}/streams/{streamBranchName}/publishRecords` with the deployment's configured RID and branch. Its service identity needs `api:streams-write` and permission to publish to the target. Palantir validates batches against the stream schema. A successful response acknowledges publication. Pipeline completion and indexed-object availability have their own checkpoints. Core IDs and tokens, Square identifiers and digests, source event references, analytics IDs, ledger transfers and source payloads stay outside this projection. [Publish Records to Stream](https://www.palantir.com/docs/foundry/api/streams-v2-resources/streams/publish-records-to-stream) · [Service identities](access.md)

## How the record becomes two objects

HealthKit, WHOOP and FinanceKit are outside this pilot. The source adapter and projection allowlists admit only the pilot purchase-category path. [Source boundaries](../ios-sources.md)

The first build can use the two stream archives as restricted inputs to a batch transform. Schedule rebuilds both on new input and as time advances, so records expire during quiet periods. Give operators and the pipeline access to the required resources. The research coordinator passes only the released aggregate fields to the agent. The archive is itself a retained copy and needs its own access and deletion policy. [Foundry streaming and archiving](https://www.palantir.com/docs/foundry/building-pipelines/streaming-compute-usage) · [AIP workflow](aip.md)

| Build step | Transformation | Check before advancing |
| --- | --- | --- |
| 1. Normalize | Parse only the declared columns. Collapse identical deliveries of a `recordId`. Map the exact pilot terms to the internal research purpose. | A duplicate ID with differing contents or incompatible facts for one grant blocks that grant and raises a content-free integrity alert. |
| 2. Reduce by grant | Suppress any grant in the terminal deletion set, regardless of arrival order. Require `decidedAt < retainUntil`, `retainUntil > now`, the exact allowed field and category. | A delete arriving first removes a future upsert from consideration. |
| 3. Build current snapshots | Emit one grant row per eligible `grantId` and one contribution row per eligible `contributionId`. Carry the grant key into the contribution row. Use the same input versions and cutoff for both builds. | Both primary keys are unique. Each contribution joins to exactly one permitted grant. Check source and output key sets as well as counts. |
| 4. Map and index | Back `ConsentGrant` and `Contribution` with separate controlled datasources. Map keys and timestamps to the ontology and bind the wire field `purchase_category` to `Contribution.purchaseCategory`. Use the grant foreign key to link each contribution to exactly one grant. The one-field pilot allows at most one current contribution per grant. | OSv2 indexes both datasources successfully. An authorized test read resolves the example keys and the link. |
| 5. Release to aggregation | Record a build version covering the input snapshots and deletion progress. Run the scoped aggregation against a consistent eligible version and check grant validity before exposing any result. | Withhold analysis on mixed build versions, failed indexing, or stale deletion state. Reconcile and retry the build. |

For the sample record the grant owns the terms, recipient, allowed field and validity window. The contribution owns the approved category and points to that exact grant. The pipeline creates both object instances by producing rows under their mapped primary keys. The OSv2 Object Data Funnel indexes those rows. A key lookup or traversal proves that the objects can be used. A stream row alone cannot give that assurance. [Object creation and datasource mapping](https://www.palantir.com/docs/foundry/object-link-types/create-object-type) · [Foreign-key links](https://www.palantir.com/docs/foundry/object-link-types/create-link-type) · [Object Data Funnel](https://www.palantir.com/docs/foundry/object-backend/overview) · [Indexing restrictions](https://www.palantir.com/docs/foundry/object-indexing/data-restrictions)

## Erasure, expiry and out-of-order delivery

Today `run_retention_sweep()` deletes due categories, and `erase_participant()` removes categories and account links while keeping the accounting evidence described in the privacy register. Extend each deletion transaction to capture the affected grant keys **before losing the mapping** and enqueue terminal tombstones atomically. Cover every possibly published grant, including work with an unknown remote outcome. A unique terminal event per grant makes repeated erasure safe. A future per-grant revocation could use this path. Today an operator initiates whole-account erasure through the [database command](../../scripts/database.ts). [Deletion functions](../../packages/db/migrations.ts) · [Erasure scope](../privacy-security-register.md#what-erasure-keeps)

The proposed terminal stream has two required fields. The operation is implicit in the destination's schema. This synthetic tombstone applies to the earlier acceptance, including every retry of that acceptance.

```json
{
  "records": [{
    "recordId": "00000000-0000-4000-8000-000000000202",
    "grantId": "00000000-0000-4000-8000-000000000001"
  }]
}
```

| Condition | Required behavior |
| --- | --- |
| Foundry unavailable during acceptance | The participant's credit is committed. Retry with backoff and jitter. Alert on oldest outstanding work and observe deletion backlog separately. |
| Publish succeeds and the worker crashes before acknowledging locally | Reclaim the lease, recheck eligibility and reuse the event ID. Canonical keys and duplicate detection yield one grant and one contribution. |
| Authorization failure or schema rejection | Surface a redacted error code and deployment/schema version. Repair permissions or isolate the invalid work item. A rejected batch stays unacknowledged. |
| Erasure races a worker after its last eligibility check | Prioritize the terminal event. Keep a restricted set of deleted grant keys, even for a delete seen before its acceptance. Replays, later duplicates and rebuilds must consult it. Keep deletion evidence until queues, archived replays and restore windows can no longer reintroduce the key, under a reviewed retention schedule. |
| The last build is still indexed when the deadline passes | The aggregate tool and saved-answer read path enforce validity at use time. Stop serving affected research output if current grants or deletion progress cannot be verified. Rebuild current snapshots and verify removal in the index. |
| Restore or backfill | Replay the deletion state first. Re-project only currently eligible records, check the indexed object and affected saved answers, then reopen research reads. |

Asynchronous sync leaves a gap between a Postgres erasure and its consumption in Foundry. Gate a research query, answer write and answer read on authoritative deletion progress. One pilot option is to have the orchestrator obtain a committed Postgres deletion watermark and require the Foundry build to cover it before serving. For the small pilot, the coordinator can take a consistent Postgres snapshot of committed deletion event IDs and verify that each appears in the restricted acknowledgments for the indexed build. That set comparison covers out-of-order delivery, including a missing earlier tombstone. A future compact watermark must preserve that guarantee under concurrent commits and deliveries. Treat unacknowledged success and missing deletion progress as unknown. Repeat the check when saving and serving a reviewed result. [AIP answer storage](aip.md)

Removing a row from a current snapshot ends one access path. For erasure, also invalidate the grant's affected aggregate and saved answers, remove or recompute derivatives, check object indexing and verify historical storage. Foundry Data Lifetime attaches deletion policies to **dataset transactions** and propagates them through supported downstream lineage. It needs a transaction layout and policy compatible with the earliest covered expiry. Stream hot storage and archives, dataset history and branches, ontology edits, agent session history, and backups each need a measured removal path. Confirm those timings against the participant promise in development before real records flow. [Data Lifetime concepts](https://www.palantir.com/docs/foundry/data-lifetime/core-concepts-data-lifetime) · [Stream indexing retention limits](https://www.palantir.com/docs/foundry/object-indexing/faq)

## Evidence to collect on the first development run

Use synthetic accounts and the examples above. The repository already tests HTTP decisions, rollback, replay and Postgres erasure. The Foundry checks below are proposed integration tests. Retain only redacted run IDs, versions, counts and timings in the integration report. [Current HTTP tests](../../apps/api/server.test.ts) · [Current governance tests](../../packages/db/governance.test.ts)

| Exercise | Observable result |
| --- | --- |
| Accept once with analytics disabled, then retry the HTTP request and stream publish | One simulated credit, one canonical contribution, one grant link. No analytics events. |
| Decline a second offer. Submit an expired offer and retry after a forced transaction rollback. | Zero research records for the decline, expiry and rolled-back attempt. A later valid committed acceptance gets its own grant. |
| Suspend the worker until the example is outside retention. Resume delivery. | The worker suppresses its upsert. The sample cannot be read from the research projection. |
| Send the tombstone before the upsert, retry both, then rebuild from archived inputs | Zero active rows or objects for the grant after each replay. Previously derived answers are inaccessible and queued for removal or recomputation. |
| Delay one index build or stop deletion processing, then request the same research answer | The research workflow holds the request. After recovery, record the observed stream, build, index and deletion timings separately. |
