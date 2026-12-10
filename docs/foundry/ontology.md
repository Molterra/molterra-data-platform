# The objects behind a weekly research answer

**Proposed ontology for the first Foundry pilot.** Two object types expose a restricted projection of an accepted decision. Two more represent work owned by Foundry. A private dataset records which grants support an answer. This lets the team find affected results during erasure without giving the agent a list of participants. The Postgres tables and pilot terms exist today. The ontology package, deployed types, actions and backing datasets are planned. [Database schema](../../packages/db/schema.ts) · [Pilot terms](../../packages/contracts/demo.ts) · [Roadmap](../roadmap.md)

## Model and relationships

```mermaid
erDiagram
    ConsentGrant ||--o| Contribution : authorizes
    ResearchQuestion ||--o{ ResearchAnswer : has_revision
    ResearchAnswer ||--o{ EvidenceMembership : depends_on
    ConsentGrant ||--o{ EvidenceMembership : supports
    ConsentGrant {
        string grantId PK
        string participantId
        string termsVersion
        string field
        string recipient
        string purpose
        timestamp decidedAt
        timestamp retainUntil
    }
    Contribution {
        string contributionId PK
        string grantId FK
        string purchaseCategory
        timestamp retainUntil
    }
    ResearchQuestion {
        string questionId PK
        string templateVersion
        timestamp weekStart
        timestamp weekEndExclusive
    }
    ResearchAnswer {
        string answerId PK
        string questionId FK
        string evidenceVersion
        string status
        integer count
        string summary
        timestamp retainUntil
    }
    EvidenceMembership {
        string answerId FK
        string grantId FK
    }
```

The arrows denote data dependencies and their cardinalities. Implement `Contribution.grantId → ConsentGrant.grantId` and `ResearchAnswer.questionId → ResearchQuestion.questionId` as ontology links. `EvidenceMembership` denotes the private dependency dataset. Keep those two joins out of the agent and researcher-facing ontology navigation. A released snapshot of eight contributions has eight distinct contributing grant keys under the one-field pilot, even when several grants belong to the same participant. [Link types](https://www.palantir.com/docs/foundry/object-link-types/create-link-type)

## Build the two source-backed types

Use immutable string primary keys and UTC timestamps. Index one current row per primary key after collapsing retries, applying tombstones and validating the grant. The worker's publish acknowledgement does not establish that an object is queryable. Reconcile the restricted backing datasets and the indexed objects against the same completed input version before opening the weekly research run. Palantir's object-type setup maps datasource columns to object properties and requires a unique primary key. [Creating an object type](https://www.palantir.com/docs/foundry/object-link-types/create-object-type) · [Ingest and reconcile](data-flow.md)

| Object / property | Source and type | Validation or use |
| --- | --- | --- |
| `ConsentGrant.grantId` | String UUID from accepted `offer_decisions.offer_id` | The decision table uses the offer key. Only a committed accept with a live contribution qualifies. |
| `participantId` | String UUID from `offers.participant_id`, private | The trusted computation can count distinct contributors, and erasure can locate all affected grants. Core user IDs and source references stay upstream. |
| `termsVersion`, `recipient`, `purpose` | Strings copied from the issued offer | Match the literal version, named recipient and use before computing the aggregate. Reject unknown combinations. |
| `ConsentGrant.field` | `offers.permitted_field` must equal `purchase_category` | The typed pilot projection represents only this field. Reject any unexpected field at ingestion. A new scope needs a reviewed terms version and new mapping. |
| `decidedAt`, `retainUntil` | Timestamps from `offer_decisions.decided_at` and `contributions.delete_after` | Group by the instant of acceptance. Read while `now < retainUntil`. Offer decision expiry is a separate upstream deadline. |
| `Contribution.contributionId`, `grantId` | String `<accepted offer UUID>/purchase_category` and the matching grant key | Replaying one submission resolves to the same object. Reject an orphan or two conflicting current values for the key. |
| `purchaseCategory` | String copied from Postgres `contributions.category`, transmitted as `purchase_category` | Accept only `groceries`, `transport`, `dining` or `other`. Map the one allowed wire field explicitly. |
| `Contribution.retainUntil` | The same UTC instant as the grant's field deadline | Exclude expired rows from queries even between sweep and reindex. |

For example, synthetic offer `00000000-0000-4000-8000-000000000001` is accepted at `2026-12-02T12:00:00Z` with `category = groceries`. Once the input version is reconciled, a restricted lookup of contribution key `00000000-0000-4000-8000-000000000001/purchase_category` yields `purchaseCategory = groceries` and `retainUntil = 2027-01-01T12:00:00Z`. Following its grant key resolves the `purchase-category-v1` terms for Molterra's `First-party purchase category research`. The agent will see only a released aggregate. [Consumer request contract](../consumer-api.md) · [Who can read these properties](access.md)

For the composite string keys, pass the complete value to an OSDK key lookup. When testing a REST path that takes the key as one parameter, use the client’s path-parameter encoding and verify the round trip with these keys on the target deployment.

## Store the research question and the answer

Use action-created objects for Foundry-owned research work. With an appropriate Object Storage v2 configuration, Palantir supports types with no backing datasource when every property is set by actions. Define their project location, primary and title keys, property types and object security explicitly. The source-backed grant and contribution types have no user edits or writeback in this pilot. The first answer can be read through the approved internal research surface. The consumer app has no reason to receive it. [Object creation options](https://www.palantir.com/docs/foundry/object-link-types/create-object-type) · [Object security](https://www.palantir.com/docs/foundry/object-permissioning/managing-object-security)

| Record | Key and fields | Writer and reader |
| --- | --- | --- |
| `ResearchQuestion` | One stable `questionId` per fixed template, purpose, recipient and closed UTC week. Store the registered template version, start and exclusive end, and processing state. The template fixes the field, category and unit. | The scheduler creates it after ingestion and deletion processing are complete through the cutoff. The agent receives a bounded task to express the certified result. |
| Private release evidence | A versioned certificate for the question, window and input snapshot. Include computed count, distinct-contributor threshold decision, rule version, upstream version and earliest contributing deadline. Maintain a restricted lookup of each contributing grant scoped to this revision. | The trusted computation certifies the inputs and the write/approval gates verify the certificate. Only the released count, window and unit enter model context. |
| `ResearchAnswer` | Stable `answerId = answer/<questionId>/<evidenceVersion>`. Store `questionId`, `evidenceVersion`, `count`, `unit`, `weekStart`, `weekEndExclusive`, bounded `summary`, review `status` and `retainUntil`. Restricted provenance records model, prompt and tool versions plus review metadata. | `storeResearchAnswer` records a validated draft. `approveResearchAnswer` is the human review action. The approved reader can retrieve only a current, live, authorized revision. |

For the week beginning November 30, 2026, a test question key is `weekly-groceries-v1/2026-11-30`. A released certificate `snapshot-01` yields answer key `answer/weekly-groceries-v1/2026-11-30/snapshot-01`, `count = 8` and `unit = accepted groceries contributions`. The six distinct contributors used to check an illustrative threshold of five remain private. A suppressed question stores at most a workflow disposition. No answer body or suppressed count is available to the reader or model. [Worked agent contract](aip.md)

## Validate the write and the read

- **On create**, the trusted writer derives the key and expected statistic from the current certificate, checks the structured draft against them and writes `draft` with the earliest applicable deadline. A repeated write for the same evidence must return the same stored result. A divergent payload for that key is a conflict. A stable key alone cannot guarantee atomicity. Serialize competing writes for a revision and reconcile an ambiguous action response by looking up the key before retrying.
- **On approval**, a named reviewer sees the proposed text, question scope, unit, period and certified count. The action checks the role, current evidence, draft state and expiry again. A stale reviewer screen cannot authorize an invalidated draft. Record who approved which revision and when. Limit direct editing so it cannot bypass either action. [Action permissions](https://www.palantir.com/docs/foundry/action-types/permissions)
- **On read**, verify purpose, recipient, active approval, freshness of the evidence and `retainUntil` at request time. Allow at most one released answer per question. Keep grant keys, previous revisions, private review metadata, computed cohort size and suppressed values off the read surface. Repeating the question cannot expose alternate overlapping groups.
- **On erasure or expiry**, use the private dependency lookup to invalidate every affected revision. Withdraw approved visibility, remove derived values from storage and caches, and verify deletion of the underlying evidence and generated copies. Block reads while reconciliation is incomplete. A recomputation uses a new certificate, a fresh release decision and review, including a check for disclosure by comparing the old and revised counts. [Erasure flow](data-flow.md) · [Access tests](access.md)

## Grow the model from the pilot

The broader domain includes `Participant`, `Source`, `ConsentTerms` and `Offer`. The first statistic needs the accepted grant's restricted participant key and its issued terms. It can run without indexing a participant directory, source registry, full offer inbox, decline events or payout ledger. A reusable `ConsentTerms` type could later hold immutable public template definitions. Proposals for offer design and contribution annotations would introduce new edits, derived data and retention obligations. Review each use and its data flows before adding the corresponding objects or actions. Postgres continues to own every offer, decision and transfer. [System boundary](../adr/0003-postgres-operational-foundry-ontology.md)

Under the proposed ontology-as-code decision, add the definitions under `packages/ontology/.ontology/ontology.mts`, pin the tooling versions, compile the ontology IR and review key, property, link and action changes alongside the shared TypeScript contracts. Seed the mock with a replayed acceptance, an orphan, an expired grant and a suppressed question. Then exercise permissions, indexing, edit behavior and erasure with synthetic data on the target Foundry stack. A mock can establish contract shape. These operational properties require the real service. [ADR 0004](../adr/0004-ontology-as-code.md) · [Palantir ontology as code](https://palantir.github.io/osdk-ts/ontology-as-code)
