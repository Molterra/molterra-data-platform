# Square merchant intake

**Pilot status.** Two processes can run locally against signed synthetic fixtures. Before a live cohort, confirm rights for the specific merchant, provider, recipient and research purpose, and implement verified enrollment and the merchant’s checkout eligibility lookup. Square limits developer-tool access to services for sellers. A merchant agreement alone does not establish rights to use Square content for Molterra research or buyer delivery. [Square Developer Terms §§1–3](https://squareup.com/us/en/legal/general/developers) · [Consumer signal capture](product/signal-capture.md)

## Where each process runs

| Boundary | Entry point | Data handled |
| --- | --- | --- |
| Merchant | `npm run sources:merchant` runs `apps/merchant/square.ts`. Square posts to `/sources/square/webhook` on the merchant’s HTTPS origin. | Verifies the original signature, filters payments and refunds, checks checkout-time enrollment and projects keyed references. Raw Square fields remain here. |
| Molterra | `npm run sources:api` runs `apps/api/sources.ts`. The merchant posts to `/v1/sources/square/signals`. | Verifies the relay signature and freshness, rejects extra fields, checks the participant’s enrollment window and creates or withdraws an offer. |
| Participant | The authenticated [consumer API](consumer-api.md) serves offers and accepts decisions. | The participant chooses a category and approves the disclosed terms before a category or credit can be recorded. |

### Merchant settings

Configure the merchant’s process with its existing `SQUARE_WEBHOOK_SIGNATURE_KEY`, `SQUARE_MERCHANT_ID` and `SOURCE_REFERENCE_KEY`. Register `SQUARE_WEBHOOK_URL` with Square using the exact **merchant** HTTPS URL including any query. Run the adapter behind the merchant’s TLS proxy. The default is `127.0.0.1:4321`. The merchant requires no Molterra database access. [Square signature verification](https://developer.squareup.com/docs/webhooks/step3validate)

Set `SOURCE_RELAY_URL` to the hosted relay URL including its path and `SOURCE_RELAY_KEY` to a dedicated high-entropy secret of at least 32 bytes shared only by the two processes. HTTP on a loopback address is supported for development. Disable body capture at reverse proxies and in tracing on both sides.

Set `MERCHANT_ELIGIBLE_PURCHASES_FILE` to the merchant-owned pilot snapshot. Its producer is the merchant’s checkout integration. For each qualifying sale the producer verifies the participant link at checkout, then derives `purchaseRef` with `sourceReference(referenceKey, 'square', 'payment', merchantId, paymentId)` and `subjectRef` with `squareSubjectRef(config, customerId)`. An authenticated enrollment must register the same subject reference with Molterra through `linkSource` before the sale. A shared customer account needs individual identification at checkout to qualify.

The file contains `{"completeThrough":"<UTC ISO timestamp>","purchases":[{"purchaseRef":"<keyed purchase UUID>","subjectRef":"<keyed customer UUID>"}]}`. Publish snapshots atomically. Advance the timestamp only after all eligibility decisions through that time are represented. Keep eligible references available for permitted refund handling, and define that retention with the merchant. Missing, invalid or lagging information that prevents a definitive decision produces a retry. A production checkout service can supply the same lookup directly.

### Molterra settings

Set `DATABASE_URL` for the consumer database and `SOURCE_RELAY_KEY` on the hosted process. Run `npm run db:migrate` as the schema owner, then `npm run sources:api` with the service role. `SOURCE_INTAKE_HOST` and `SOURCE_INTAKE_PORT` default to `127.0.0.1:4320`. Keep Square keys and the checkout eligibility file on the merchant side.

For an existing fixture setup, retain the participant database and reference key to preserve links, deduplication and refund matching. Start the relay and adapter before repointing the Square subscription to the merchant. Shut down the old combined webhook endpoint. A live migration would also have to drain pending deliveries at the merchant and reconcile gaps against its checkout ledger. Rotating `SOURCE_REFERENCE_KEY` requires versioned matching because a new key changes all identifiers.

## Timing, duplicates and failures

- A completed receipt-bearing payment for an eligible purchase can create one pending offer. The original payment time must fall within the current enrollment and the 24-hour freshness window. An offline payment also requires a usable original device time. The provider event time remains the start of the existing offer-latency metric.
- Merchant-side rejected and ignored events remain there. The relay protocol carries only the event kind, opaque delivery and purchase references and, for purchases, an opaque participant-link reference and two timestamps. The original payment time is used for the transient eligibility check. A timestamped HMAC binds each message to the hosted route. Retries reuse the stable delivery and purchase references.
- A duplicate delivery or another update for a purchase leaves one offer. A pending or completed refund can withdraw a pending offer or prevent an offer if it arrives first. An expired or decided offer retains its outcome. Refunds neither issue nor reverse credits.
- A merchant lookup or relay failure returns 503 so Square can retry. Square retries for up to 24 hours. Reconcile beyond that window at the merchant and label late evidence. A delayed event outside the offer window must not prompt someone as if they had just checked out. [Square delivery and retries](https://developer.squareup.com/docs/webhooks/overview)
- `npm run sources:health` reports hosted outcomes and webhook-event-to-offer times. Historical counters from the old combined service can include prefilter failures. For a new cohort use an independent merchant aggregate of eligible checkouts to measure missed and late offers. An absent webhook is invisible to the relay. [How to measure coverage](product/signal-capture.md#measure-the-gaps)

The existing seven-day delivery-digest sweep and purchase deduplication continue to apply. Run the [platform checks](development.md) with a disposable PostgreSQL 16 to exercise both HTTP hops, replays, disconnection, refunds and account erasure.
