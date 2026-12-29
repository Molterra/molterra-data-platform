# Consumer API

The iPhone app signs in through Molterra Core. This service accepts that sign-in once, then issues its own short-lived consumer session. Every inbox read, decision and credit is bound to the participant linked to that Core account.

## Verifying a Core sign-in

Core access tokens are HS256 JWTs signed with Core's private `JWT_SECRET`. Core also checks workspace membership and the session version against its own database on every request. A token signature alone therefore cannot prove the sign-in is still valid, and this service must not hold Core's secret or read Core's database.

`POST /v1/session` forwards the app's Core access token once to Core's existing `GET /me` with `Authorization: Bearer`. Core validates the signature, expiry, membership and revocation. This service reads only `user.id` from the response and discards the rest. The Core token is never stored or logged. `CORE_API_URL` (default `https://api.molterra.co`) must be an `https` origin.

- Core `401` or `403` → `401 core_sign_in_required`. The app should refresh with Core and retry.
- Core timeout, redirect, other status or malformed body → `503 core_unavailable`. No session is issued.

The Core account is linked to one participant by `(issuer, subject)` = (Core API origin, Core user ID) in `participant_identities`. The first sign-in creates the participant. Concurrent first sign-ins create exactly one.

Consumer sessions last 15 minutes. Only a SHA-256 digest of the token is stored. When the session expires the app signs in again with a current Core access token, so a Core revocation takes effect within 15 minutes. `npm run db:purge` removes expired sessions.

## Endpoints

All requests are from a native client. A request carrying `Origin` or `Sec-Fetch-Site` gets `403`. Every response is JSON with `Cache-Control: no-store`.

| Request | Authorization | Result |
| --- | --- | --- |
| `POST /v1/session` | `Bearer <Core accessToken>` | `201 {"token":"mcs_…","expiresAt":"…"}` |
| `DELETE /v1/session` | `Bearer <consumer token>` | `204`; the token stops working |
| `GET /v1/sources/square` | `Bearer <consumer token>`, empty body | Current enrollment availability, active link and pending Square offers |
| `POST /v1/sources/square` | `Bearer <consumer token>`, JSON `{"pass":"<one-time pass>"}` | Pairs an authenticated shopper using the store pass |
| `DELETE /v1/sources/square` | `Bearer <consumer token>`, empty body | Stops new offers for this shopper only |
| `POST /v1/shopping-offer` | `Bearer <consumer token>`, empty body | `200 Offer` issues or recovers a quote without receiving a category |
| `GET /v1/local-history` | Consumer session, empty body | `200` returns a base64 account scope to unlock the phone's local archive. Never log or cache it. There is no upload endpoint. |
| `PUT /v1/sources/square/alerts` | Consumer session, linked store, explicit consent | `204` registers one phone. Use the ordered JSON keys `consent` (checkout-alerts-v1), `environment` (sandbox or production) and `device` (lowercase hex APNs token). |
| `DELETE /v1/sources/square/alerts` | Consumer session, empty body | `204` removes store push enrollment. For device-scoped sign-out send the optional X-Checkout-Device header containing the lowercase SHA-256 hex digest of the lowercase token hex string. See [offer alerts](ios/offer-alerts.md). A linked checkout response includes `alerts` when the service is configured. |
| `GET /v1/offers` | `Bearer <consumer token>` | `200 {"offers":[Offer…]}` every pending offer (up to 100) first, then the 50 most recent decided, expired or withdrawn ones |
| `GET /v1/offers/{offerId}` | `Bearer <consumer token>` | `200 Offer` |
| `POST /v1/offers/{offerId}/decision` | `Bearer <consumer token>`, `Content-Type: application/json` | `200 Offer` with the recorded status. Only an approval includes a category in the request. |
| `GET /v1/credits` | `Bearer <consumer token>` | `200 {"balanceCents":25,"currency":"USD","simulated":true,"credits":[{"offerId","amountCents","recordedAt"}]}` |

`Offer` is `{"offerId","status":"pending|accepted|declined|expired|withdrawn","rewardCents","currency":"USD","simulated":true,"expiresAt","terms":{"version","recipient","purpose","retentionDays","fields":["purchase_category"]}}`. Participant and analytics IDs never leave the server.

A decision body is exactly `{"decision":"accept","category":"groceries|transport|dining|other"}` or `{"decision":"decline"}`, at most 256 bytes. Any other key, a duplicate key or a category on a decline returns `400 invalid_input`.

| Status | Meaning |
| --- | --- |
| `401 sign_in_required` | Consumer token missing, unknown or expired. Call `POST /v1/session` again. |
| `404 not_found` | The offer does not exist or belongs to another participant. The two cases are indistinguishable. |
| `409 conflict` | A different decision is already recorded. Repeating the same decision returns `200` and never issues a second credit. |
| `410 expired` | The offer expired before the decision. |
| `410 withdrawn` | The purchase was refunded before the decision. |
| `415 json_required` | Missing JSON content type on a decision. |

## Checkout connections

All three routes return `200 {"available":true,"linked":true,"offers":[Offer…]}` on success. The booleans report whether new pairings are enabled and whether the current account has an active link. Up to 100 pending Square offers are included, excluding self-reported shopping quotes. Closing the link does not withdraw an existing offer. Review and decide each offer through its exact ID. The phone refreshes on foreground entry and when opening Inbox, then every 30 seconds while Inbox is active with a linked store.

Use the exact compact pass body, with no extra fields. Invalid or expired passes can return `400` or `410`. A consumed pass or competing enrollment returns `409`. If the [enrollment key](square-intake.md#pair-a-shopper) is absent, new pairing returns `503`. Never log the pass, bearer token or request body.

## Shopping chat

`POST /v1/shopping-offer` accepts no content. It requires a consumer session. The endpoint returns `503 study_unavailable` when this build lacks the Foundry outbox role or the database lacks the outbox insert privilege or payload function. This check does not establish worker or destination health.

The server locks the participant and issues or recovers the current pending quote using an opaque participant/day/slot reference. The pilot allows six decided quotes per UTC day, enough to try each shortcut once without issuing unlimited simulated credits. No shortcut identity is sent. Quotes expire at the next UTC midnight. Exhaustion returns `410 expired`. Abandoned reviews reuse the pending quote. Neither review nor account storage approves a contribution.

The existing decision route accepts exactly one reviewed category. Retries use the same offer ID. In the integrated service, the decision, retained category, simulated transfer and Foundry event commit together. The sync worker rechecks the grant and retention, then sends only the category and scoped metadata. Account erasure and expiry propagate deletions. See [connected test dependencies](ios/consumer-onboarding.md#connected-test-dependencies).

## Running locally

```sh
export DATABASE_URL=postgres://dev:local_ci@127.0.0.1:55433/consumer_test
npm run db:migrate                            # as the schema owner; the API does not migrate
npm run api                                   # 127.0.0.1:4319; HOST and PORT override
npm run offer:synthetic -- <core-user-uuid>   # development only: one synthetic offer for that account
```
