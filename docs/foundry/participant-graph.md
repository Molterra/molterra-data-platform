# A participant’s history in one study

**Design proposal for the purchase-category pilot.** Use one shared ontology of object types. Each enrolled person gets a private account record and, after the first eligible acceptance, a pseudonymous research object for that study. Following its links assembles the person’s authorized history at read time. Keeping each observation attached to its own grant lets one category expire while a later one remains visible.

The current backend has verified participant sessions, immutable offer terms, decisions, contributed categories and a reward ledger. The study registry, study linkage grant language, scoped IDs, Foundry outbox and research graph below are proposed work. The pilot can run a synthetic end-to-end test using Postgres before a Foundry stack is available. [Current database model](../../packages/db/schema.ts) · [Current pilot terms](../../packages/contracts/demo.ts) · [Foundry deployment plan](data-flow.md)

## Objects, links and access

| Object | Identity and relationship | Where it belongs |
| --- | --- | --- |
| Participant | One internal consumer UUID per verified account. A restricted identity table maps it to a Core subject. A shared phone or merchant account supplies no proof of identity. | Consumer Postgres. The participant API authorizes each request against the signed-in account. |
| Study and ConsentTerms | A study names its operator, purpose, source, allowed fields and linkage window. An immutable terms version records exactly what was shown, including the reward, retention and named recipient. | Versioned definitions. The study and terms travel with accepted observations. |
| StudyParticipant | One randomly allocated UUID per internal participant and study. An explicit study disclosure authorizes comparing that person’s approved categories within that study. | Restricted internal mapping with a unique pair constraint. Only the study-scoped UUID enters research. Create the research root on first eligible acceptance. |
| Offer | One quote for a unique, eligible checkout. Its expiry limits the time to decide. Only acceptance creates a research grant. | Postgres holds pending, accepted, declined, expired and withdrawn states for the inbox. A decline or unanswered offer makes no research object. |
| ConsentGrant | One immutable acceptance binds an offer’s participant, terms, field, recipient and purpose. Mint a scoped grant UUID for publishing and retain the protected mapping to the operational acceptance. | Postgres owns the decision. The research copy links to the scoped participant and terms. |
| Contribution | One typed field value under exactly one grant. Mint a stable record UUID per grant and field. Query the participant’s live contributions through its grants. | The authorized research view. The buyer-access milestone is separate. |
| Reward transfer | One balanced transfer per accepted offer. A retry returns the recorded outcome. | Postgres ledger. The amount shown in the inbox is the simulated reward; research queries never need an individual’s balance. |

```mermaid
erDiagram
    STUDY ||--o{ STUDY_PARTICIPANT : scopes
    STUDY ||--|{ CONSENT_TERMS : defines
    STUDY_PARTICIPANT ||--o{ CONSENT_GRANT : authorizes
    CONSENT_TERMS ||--o{ CONSENT_GRANT : governs
    CONSENT_GRANT ||--o{ CONTRIBUTION : permits
```

For the synthetic example below, a researcher with this study's permissions would see this root and its edges. The server resolves each contribution at read time. After the example's retention deadline, that edge must disappear even if the deletion sweep has not run yet.

```json
{
  "type": "StudyParticipant",
  "studyId": "molterra-purchase-category-pilot",
  "studyParticipantId": "7d43ba21-8565-43eb-a62d-385b51d6a910",
  "grants": [
    {
      "grantId": "60238da2-60bd-4a6a-bf9e-aeb551b4cf7f",
      "contributionIds": ["8554af82-406d-4815-a315-1352feba1b69"]
    }
  ]
}
```

“Anonymous” would overstate the guarantee. An authorized service can resolve the identity bridge for access and erasure, and a detailed history can itself identify someone. Keep that bridge in the consumer service. Use a fresh scope for another study, tenant or recipient, including fresh grant and record IDs. No participant search across studies, contact details, fingerprint, merchant/customer identifier, ledger ID or offer-scoped analytics ID belongs in a research export. A research reader needs the study, purpose and identity-data marking; aggregate release has its own disclosure review. Rotate credentials and encryption keys without reallocating pseudonyms. If a mapping is exposed, suspend its reads and rebuild under new scoped identifiers through audited deletion and reissue. [Access design](access.md) · [Cross-study linkage decision](../edge-cases.md#ec-24)

## The first data point

A merchant confirms a qualifying checkout during an active enrollment. A participant chooses **Groceries** and approves 30-day retention for Molterra’s first-party purchase-category research in exchange for a simulated USD 0.25 credit. The participant supplies the category. The merchant supplies only eligibility. The proposed review must also disclose that Molterra can link approved categories within this study while each field is retained. For example, “Molterra can compare the purchases you choose to share in this study for 30 days after each approval.” Evaluate comprehension before using this language. Existing v1 decisions cannot seed a linked history without that authorization.

The [synthetic record](examples/purchase-contribution.v1.example.json) and [JSON Schema](examples/purchase-contribution.v1.schema.json) define a proposed internal projection. The three UUIDs are independent synthetic research IDs. `schemaVersion` versions the object format. The proposed `purchase-category-study-v2` versions the participant agreement. A schema update alone never widens anyone’s grant.

| Element | Representation and source of truth |
| --- | --- |
| Identity | `studyId` and `studyParticipantId` identify the root. `recordId` and `grantId` identify its linked objects. Proposed mappings stay stable on retries and are unique within their study. |
| Content | `field` is exactly `purchase_category`. `value` is one of `groceries`, `transport`, `dining` or `other`. `valueOrigin` is the study-defined constant `participant_selection`. Choosing Other is an explicit response. A missing response has no record. |
| Authority | `termsVersion`, `purpose` and `recipient` must match the persisted offer and its accepted, authorized study grant. Source eligibility alone cannot populate them. |
| Time | `acceptedAt` comes from the committed decision. `retainUntil` copies the stored contribution deletion deadline, exactly 30 × 24 hours after acceptance in this pilot. Both are UTC. Deny reads at or after the deadline. |
| Provenance and timing limits | The checkout reference, provider callback time, ingestion time and offer issue time stay in operations for enrollment, deduplication and latency checks. The fixture dates the participant’s response. It cannot establish the exact purchase time. A study requiring transaction time or items needs a separately reviewed source, field and consent version. |

### How each source reaches the model

| Source or action | Result for this pilot |
| --- | --- |
| Merchant checkout relay | Signed references can create one eligible offer. Duplicate, stale or unlinked signals, shared-shopper ambiguity and refund-before-offer require explicit handling at intake. A qualifying event carries no category. |
| Participant category selection | Approval in the authenticated review writes the choice and one simulated credit together. This is the sole origin for the contribution object. |
| Shortcut, Wallet tap or selected merchant notification | A generic local reminder can help someone find the inbox. Its execution, timing and input yield no research record or reward. |
| Receipt screenshot | A future participant-selected receipt preview could suggest a category on-device. Current projection has no image, extracted text, inferred category or receipt-upload path. A new method must specify who confirms the field. |
| WHOOP, HealthKit and FinanceKit | WHOOP and HealthKit data are excluded from third-party offers, including screenshot-derived measurements. FinanceKit is outside this pilot. None have a field in this contract. |
| Declined, offline, missed or outside coverage | Keep study history silent. “No observation” has several possible causes and cannot establish a negative fact about the participant. Quantify gaps with independent authorized cohort totals. |

For each future field, the source owner proposes one registry entry with a stable field name, meaning, type, units or enum, qualifying source and rights, capture method, clock and precision, participant preview, intended recipient, purpose, linkage, retention, erasure path and quality checks. Give it its own typed schema and reviewed terms version before enabling it. General-purpose attributes, opaque vendor payloads and free-form notes have no place in the pilot schema.

## Enforce it across retries and deletion

1. Commit acceptance, contribution and transfer atomically. In the proposed transaction also allocate stable research mappings and enqueue an outbox reference. The worker rereads the canonical row at delivery time. A worker timeout cannot affect the credited balance.
2. At publish **and read**, verify study membership, role/purpose, accepted field, current grant, recipient, retention and absence of erasure. Compare dates and IDs to the authoritative grant. JSON Schema can verify structure and allowed constants; an otherwise valid record can still belong to another study participant. Reject or quarantine invalid references without copying the payload to logs.
3. Repeated publication of a given record ID yields one object. A later withdrawal, expiry or erasure emits a value-free, versioned tombstone. Consumers retain the minimum deletion watermark through the replay window, reject older updates and give deletion precedence on ties. Remove expired content from the worker queue and suppress access while hard deletion reaches derived datasets and caches. Review backup expiry and replay deletion evidence after restore before enabling reads.
4. Disconnecting a source stops future prompts. It has different effects from erasing an account or withdrawing a grant. In the proposed study, a grant withdrawal removes that grant’s observation. Account erasure removes every study membership and observation reachable through its authorized mappings. Commit the required scoped tombstone IDs before erasing the bridge. Remove a research root once it has no live grants; a study root must never become an index of past participation. The operational ledger follows its independent accounting policy.
5. Release tests must reject unknown fields, expired or legacy terms, a category outside the enum, a source event with no acceptance, a join across participants or studies and a replay following deletion. Exercise a denied-purpose reader, revocation during a worker outage, account erasure while syncing, an offer expiring at approval, and a restored backup whose source row predates a tombstone. Assert one credit, zero unauthorized reads and an auditable deletion acknowledgment. Keep disconnected weeks unknown. [Retention and erasure controls](../development.md) · [Foundry data flow](data-flow.md)
