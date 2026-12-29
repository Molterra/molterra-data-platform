# Consumer API

The iPhone app signs in with Apple, Google, an emailed code or Molterra Core. This service verifies that sign-in once, then issues its own short-lived consumer session. Every inbox read, decision and credit is bound to the participant linked to that account.

## Verifying a Core sign-in

Core access tokens are HS256 JWTs signed with Core's private `JWT_SECRET`. Core also checks workspace membership and the session version against its own database on every request. A token signature alone therefore cannot prove the sign-in is still valid, and this service must not hold Core's secret or read Core's database.

`POST /v1/session` forwards the app's Core access token once to Core's existing `GET /me` with `Authorization: Bearer`. Core validates the signature, expiry, membership and revocation. This service reads only `user.id` from the response and discards the rest. The Core token is never stored or logged. `CORE_API_URL` (default `https://api.molterra.co`) must be an `https` origin.

- Core `401` or `403` → `401 core_sign_in_required`. The app should refresh with Core and retry.
- Core timeout, redirect, other status or malformed body → `503 core_unavailable`. No session is issued.

The Core account is linked to one participant by `(issuer, subject)` = (Core API origin, Core user ID) in `participant_identities`. The first sign-in creates the participant. Concurrent first sign-ins create exactly one.

Consumer sessions last 15 minutes. Only a SHA-256 digest of the token is stored. When the session expires the app signs in again with a current Core access token, so a Core revocation takes effect within 15 minutes. `npm run db:purge` removes expired sessions.

## Apple, Google and email-code sign-in

Core verification remains the default. The separate synthetic pilot in [proposed ADR 0007](adr/0007-consumer-sign-in.md) requires explicit activation. It cannot authenticate a Core account. Keep native routes disabled for production pending approval of the identity policy. Each route takes up to 8 KB of JSON. Requesting a code returns `202 {}`. Only the three sign-in exchanges issue a session with `201 {"token":"mcs_…","expiresAt":"…"}`. The token works like the one from `POST /v1/session` but lasts 30 days, because these sign-ins cannot be repeated without the person; `DELETE /v1/session` ends it.

| Request | Body | Checks |
| --- | --- | --- |
| `POST /v1/session/apple` | `{"identityToken":"<JWT>","nonce":"<lowercase UUIDv4>"}` | RS256 signature against `https://appleid.apple.com/auth/keys`; issuer `https://appleid.apple.com`; audience `APPLE_BUNDLE_ID`, unexpired, issued in the last ten minutes, signed SHA-256 of the fresh device nonce, used once |
| `POST /v1/session/google` | `{"idToken":"<JWT>"}` | RS256 signature against `https://www.googleapis.com/oauth2/v3/certs`; issuer `accounts.google.com`; audience one of `GOOGLE_CLIENT_IDS`; not expired |
| `POST /v1/session/email/code` | `{"email":"…"}` | `202 {}`. Emails a six-digit code that lasts 10 minutes. At most once per minute per address, 15 requests per minute per direct peer on this process and 30 sends per rolling minute across the pilot. Limited requests get the same answer. |
| `POST /v1/session/email` | `{"email":"…","code":"123456"}` | The code is right, unexpired and unused. Five wrong guesses spend it. |

- `401 sign_in_rejected`: the token or code did not verify. No session is issued.
- `503 sign_in_unavailable`: the provider's signing keys or the email provider could not be reached. A code that was not delivered is not kept.
- `400 invalid_input`, `415 json_required`: malformed body or content type.
- `404 not_found`: that method is not configured on this deployment.

Signing keys are cached, refetched for an unknown key ID at most once a minute, and refetched hourly so a withdrawn key stops being trusted. The first sign-in for an account creates the participant; the stored identity is the issuer plus a keyed digest of the provider account ID or the lower-cased address, so the database holds no account ID, address, token or code. Each method links its own participant: the same person signing in two ways has two accounts.

| Setting | Turns on |
| --- | --- |
| `CONSUMER_NATIVE_SIGN_IN=pilot` | Local synthetic accounts only. Requires a loopback bind and a non-production environment. Deployed clients must continue to verify through Core. |
| `SIGN_IN_DIGEST_KEY` | Required with any method below; at least 32 characters. Changing it disconnects existing accounts. |
| `APPLE_BUNDLE_ID` | Apple, e.g. `co.molterra.consumer` |
| `GOOGLE_CLIENT_IDS` | Google; comma-separated iOS client IDs |
| `RESEND_API_KEY` and `EMAIL_FROM` | Email codes through Resend. `RESEND_API_BASE` points at a stand-in for local tests. |

`npm run db:purge` also removes expired codes.

## Saving account setup

`/v1/account` is only for native Apple, Google or email sessions, not Core. All methods require a configured `DELETION_DATABASE_URL`. Saving or deleting also checks database identity and deletion privileges. An authenticated read can still work if the deletion database is unavailable. Use synthetic accounts only until the identity, retention, provider revocation and deployment reviews are complete. Never log request bodies or authorization headers.

- `GET` returns `accountTerms` (the version and participant-facing notice) and `account` (null until saved). Display that notice before asking for storage permission, separate from sign-in. Only send `acceptAccountStorage: true` on an explicit save. A saved account includes the fields below except the acceptance flag, plus the server's `savedAt` timestamp.
- `PUT` with JSON (2 KB maximum) records the account after the person explicitly elects to save it. The identity fields are immutable thereafter (`409` if changed); subsequent saves replace the choice snapshot. Missing fields, unknown fields, unknown areas, duplicates, invalid dates or ages outside 18–120 return `400`. No location coordinates, device permissions, assistant names or source content are accepted.
- `DELETE` erases the authenticated participant through the existing erasure routine, including the profile, sign-in link and every session. No participant ID is accepted as an input. The existing ledger and external erasure limits still apply. `DELETE /v1/session` only signs out.

```json
{"terms":"account-v1","acceptAccountStorage":true,"firstName":"Pat","lastName":"Lee","birthDate":"1990-04-23","state":"MO","zip":"63130","areas":[],"rewardProgram":false,"preciseLocation":false,"analytics":false}
```

For edits, include the exact `savedAt` string from the last successful read or save. Missing or stale versions on an existing account return `409`; never automatically replay a stale consent over a newer change. `areas` contains only selected names from `purchases`, `rides`, `assistants`, `places`, `bills`, `merchants`. This is a setup preference, **not** an offer approval or permission to publish a record to Foundry.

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

When APNs registration is configured, the service includes `pushAvailable: true` for the pairing screen. An enrolled account can send the optional `X-Checkout-Device` fingerprint on refresh. With an active destination the response includes `thisPhone`, a boolean indicating whether that specific destination matches. Neither the token nor the fingerprint is returned. The user can explicitly move alerts to a different phone.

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
