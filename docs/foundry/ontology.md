# Ontology design

Status: **proposed**. The [study participant graph](participant-graph.md) refines the earlier consumer-wide participant key into one research identity per participant and study. The participant account, offer inbox, and identity bridge remain in consumer Postgres. Foundry’s research view starts at the first accepted, authorized contribution.

## Object types

| Object | Primary key | Properties (pilot) | Source |
| --- | --- | --- | --- |
| `Study` | `studyId` | Operator, approved purpose, authorized sources and linkage scope | Proposed study registry |
| `StudyParticipant` | `studyParticipantId` (research UUID) | Link to one study | Proposed restricted Postgres mapping for an authorized account and study |
| `Source` | `sourceId` | Approved source type and status for the study | Source registry metadata |
| `ConsentTerms` | Study and terms version | Field, recipient, purpose, retention, linkage, quoted reward policy and currency | Versioned study and offer terms |
| `ConsentGrant` | `grantId` (research UUID) | `acceptedAt`, terms version and retention deadline | Accepted decision and protected grant mapping |
| `Contribution` | `recordId` (research UUID) | Field, typed value, value origin, `retainUntil` | Accepted field row and protected record mapping |

Operational account, offer, payment, source-event and analytics identifiers stay with their respective services. Only consented records and the metadata needed to enforce their terms enter the research graph.

## Links

```
Study 1--* StudyParticipant 1--* ConsentGrant 1--* Contribution
Study 1--* ConsentTerms     1--* ConsentGrant
Study *--* Source
```

An accepted offer yields at most one grant in the pilot and exactly one category per grant. Postgres preserves the original offer and quoted reward. The [internal record contract](examples/purchase-contribution.v1.schema.json) and [synthetic example](examples/purchase-contribution.v1.example.json) describe what the proposed worker may publish. Each graph read must recheck purpose, grant and retention.

## Actions

Actions change Foundry-owned state only. Consent and money change in Postgres through the API.

| Action | Who | Effect |
| --- | --- | --- |
| `proposeOfferDesign` | Research, AIP | Creates a draft offer design (field, purpose, reward) for human review. Issuing a real offer still goes through the API. |
| `annotateContribution` | Research | Adds research labels to a contribution within its purpose. |

## Defining the ontology in code

We will keep the ontology in `packages/ontology/.ontology/ontology.mts`, written with `@osdk/maker` and compiled to an Ontology IR file that is reviewed in each PR. The same tooling serves a local mock Foundry API with seed data, so tests run without a stack. [Ontology as code](https://palantir.github.io/osdk-ts/ontology-as-code)

- These packages are pre-1.0 and experimental. Pin exact versions and read the changelog before upgrading.
- The tooling produces the IR; it does not upload it to a stack. Deploying it is a separate, administrator-run step. *(needs stack)*
- The object shapes come from `packages/contracts`, the same source as the Postgres types, so the two cannot drift silently.
- If the ontology is later edited in Foundry's Ontology Manager, import it back with `@osdk/maker-import` and keep code as the source of truth.

The TypeScript services read through a generated OSDK package and `@osdk/client`, server-side only.
