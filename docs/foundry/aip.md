# How we will use AIP

Status: **planned**. Nothing here runs yet.

## Uses, in order

| Use | AIP feature | Input | Output | Human in the loop |
| --- | --- | --- | --- | --- |
| Research summaries | AIP Logic function | Contributions under `molterra-product-research` | Aggregate findings | Research reviews before sharing |
| Offer design | AIP Logic, `proposeOfferDesign` action | Uptake, decline reasons, reward cost | Draft offer (field, purpose, reward) | Product approves; the API issues real offers |
| Source health triage | AIP Agent | Source-health metrics, overdue deletions | Ranked alerts and suggested steps | On-call acts |
| Participant support, later | AIP Agent | The asking participant's own records | Plain-language answers | Support reviews |

## Guardrails

- AIP reads through the ontology, so it inherits markings and purpose restrictions. A function never gets a wider purpose than its inputs.
- AIP never issues offers, changes consent or moves money. It proposes; people and the API decide.
- No individual-level output leaves Foundry. Outputs used by the app are aggregate or belong to the requesting participant.
- Models receive short local keys, not long identifiers, and code maps them back. This avoids silently corrupted IDs.
- Each Logic function ships with an evaluation set and a recorded pass threshold before production use.

## How it reaches the product

The consumer API reads approved AIP outputs, such as an approved offer design, through the OSDK. The iPhone app only sees what the API returns. [AIP Logic](https://www.palantir.com/docs/foundry/logic/getting-started)
