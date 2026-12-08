# Square merchant intake

The intake service accepts Square webhooks from the one pilot merchant and turns a receipt-ready purchase of an enrolled shopper into an offer. The adapter in `packages/sources/square.ts` verifies the signature and filters each event before the store sees it. It replaces every Square identifier with a keyed digest. Molterra stores no payment, customer, merchant or location IDs, amounts, receipts, notes or merchant names. [Square webhook signatures](https://developer.squareup.com/docs/webhooks/step3validate) · [Payment events](https://developer.squareup.com/reference/square/webhooks/payment.updated) · [Refund events](https://developer.squareup.com/reference/square/webhooks/refund.updated)

## Run it

```sh
export DATABASE_URL=...                    # the consumer database
export SQUARE_WEBHOOK_SIGNATURE_KEY=...    # from the webhook subscription
export SQUARE_WEBHOOK_URL=https://...      # notification URL exactly as registered (part of the signature)
export SQUARE_MERCHANT_ID=...              # the pilot merchant; other merchants are discarded
export SOURCE_REFERENCE_KEY=...            # 32+ characters; keys the stored digests, do not rotate (see below)
npm run db:migrate                         # as the schema owner; the intake server does not migrate
npm run sources:api                        # POST /sources/square/webhook on SOURCE_INTAKE_HOST:SOURCE_INTAKE_PORT (127.0.0.1:4320)
npm run sources:health                     # counts by outcome and reason, last-seen times, offer latency
```

## What each delivery does

| Signed event | Result |
| --- | --- |
| `payment.created`/`payment.updated`, `COMPLETED` with a receipt number, linked customer, created within 24 hours | One offer with the pilot terms, expiring 24 hours after receipt (`accepted.offer_created`) |
| Same Square `event_id` again | `duplicate.delivery`, no change |
| Another update for an already-offered payment | `duplicate.purchase`, no change |
| Not completed, no customer, other merchant, other event type, older than 24 hours | Discarded at the adapter (`ignored.*`) |
| Customer not linked or disconnected | `ignored.unlinked`; only the delivery digest and a counter are kept |
| `refund.*` `PENDING`/`COMPLETED` for a pending offer | Offer withdrawn and no longer acceptable (`accepted.offer_withdrawn`) |
| Refund after the offer expired unanswered | `ignored.refund_after_expiry`; the offer stays expired |
| Refund after the participant decided | `ignored.refund_after_decision`; the decision and its single credit stand |
| Refund before the payment signal | Tombstone; a later payment signal is `ignored.refunded` |
| Bad signature, malformed, oversized, created more than 5 minutes in the future | 401/400/413, `rejected.*`, nothing else stored |

Verified deliveries answer 200 so Square stops retrying. A store failure answers 503 and the transaction rolls back, so Square's retry is processed as new. The participant row lock and the purchase row serialize a refund racing an acceptance: one of them wins.

## Participant link

`linkSource` records a participant against `squareSubjectRef(customer_id)`, a keyed digest of the merchant's customer ID. The enrollment flow, bound to the authenticated Molterra account, will call it; `unlinkSource` disconnects. A subject can be linked to one participant at a time.

## Retention

Delivery digests exist for retry deduplication; `npm run db:purge` removes those older than 7 days. Purchase digests stay with their offer so a payment can never produce a second offer, until the participant's account is erased.

`SOURCE_REFERENCE_KEY` cannot be rotated in place. A new key changes every digest. Refunds would then miss existing offers, links would stop matching, and later updates to an offered payment could create a second offer. Rotation needs a versioned key that is checked alongside the old one until the old offers and links age out. That is not built.
