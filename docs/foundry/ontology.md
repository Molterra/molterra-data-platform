# Ontology design

Status: **proposed**. Names are API names; display names can change freely.

## Object types

| Object | Primary key | Properties (pilot) | Source |
| --- | --- | --- | --- |
| `Participant` | `participantId` (consumer UUID, not Core's user ID) | `status` (active, erased), `enrolledAt` | Postgres `participants` |
| `Source` | `sourceId` | `kind` (square, ...), `status` | Source registry |
| `ConsentTerms` | `termsId` | `field`, `recipient`, `purpose`, `retentionDays`, `rewardMinor`, `currency`, `version` | Issued offer terms |
| `Offer` | `offerId` | `status` (pending, accepted, declined, expired, withdrawn), `issuedAt`, `expiresAt` | Postgres offers |
| `ConsentGrant` | `grantId` (accepted decision ID) | `decidedAt`, `expiresAt` (retention end), `revokedAt` | Accepted decisions |
| `Contribution` | `contributionId` | `field`, `value` (for the pilot, a `purchase_category`), `retainUntil` | Accepted field rows |

Not in the ontology: Core identifiers, consumer session tokens, Square IDs or their digests, receipt data, ledger amounts per participant (aggregate reward cost is enough for research), analytics IDs.

## Links

```
Participant 1--* Offer *--1 ConsentTerms
Offer       1--0..1 ConsentGrant 1--* Contribution
Offer       *--1 Source
```

Every `Contribution` links to exactly one `ConsentGrant`. A contribution without a grant must not exist; the sync worker rejects it and the Foundry pipeline drops it.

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
