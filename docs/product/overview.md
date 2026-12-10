# Product overview

## What Molterra's consumer product is

People are paid to share specific, consented pieces of their own data. Each request names one field, the recipient, the purpose, how long it is kept, when the offer expires and the reward. The participant approves or declines each one. Nothing is collected in bulk, and nothing is shared beyond what the accepted terms name.

The first pilot asks for one field: the **purchase category** of a receipt-ready purchase at one participating merchant, for Molterra's own research, kept 30 days, for an illustrative 25-cent credit. These values are development choices, not commitments. Credits are simulated until the real-rewards milestone. [Pilot design](../architecture.md)

## Who uses it

| User | What they do | Where |
| --- | --- | --- |
| Participant | Signs in, links a source, reviews offers, accepts or declines, sees credits | Molterra iPhone app (`ios/`) |
| Merchant / source partner | Sends a signed event when an enrolled shopper completes a purchase | Merchant-operated adapter in `apps/merchant/` and Molterra intake in `apps/api/` |
| Molterra research and operations | Designs offers, studies consented contributions, runs retention and erasure | Foundry (ontology, analysis, AIP) and operator commands |
| Buyer, later | Receives a consented, purpose-limited data product | Foundry, after the buyer-access milestone |

## The product loop

The TypeScript participant API, merchant adapter and offline Expo preview implement parts of this design. Native enrollment and inbox, APNs delivery and Foundry sync are planned. [Signal capture and coverage](signal-capture.md)

1. A source signals that an enrolled participant made an eligible purchase. The signal carries an opaque reference only.
2. The backend issues an expiring offer and the app shows it in the inbox, with or without push.
3. The participant reads the terms and accepts or declines.
4. On acceptance, the backend stores only the named field and credits the participant in one transaction.
5. The consented record flows to Foundry, where it becomes part of the ontology for research and AIP workflows, under the same purpose and retention.
6. When retention ends or the participant erases their account, the record is deleted in Postgres and in Foundry.

## What we are not building

- Background collection of notifications, bank feeds, health or wearable data. HealthKit and WHOOP data are never offered to third parties. [Source decisions](../ios-sources.md)
- Selling raw purchase payloads. Receipts, amounts and merchant names are never stored.
- A separate consumer app. Consumer screens ship inside the existing Molterra iPhone app.

## Success measures for the pilot

Comprehension of recipient, field and payout timing; the accept, decline and expiry mix; repeat participation; cost per usable contribution; source-to-offer latency. Definitions live in [analytics.md](../analytics.md) and [architecture.md](../architecture.md#pilot-decisions-and-evidence).
