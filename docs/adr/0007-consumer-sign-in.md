# 0007. The consumer API verifies Apple, Google and email-code sign-ins itself

- Status: Proposed
- Date: 2026-12-26
- Deciders: Arjun Mathur

## Context

[ADR 0002](0002-core-sign-in.md) sends every participant through Molterra Core. Core's accounts belong to the Meeting Notes product: a new Core account gets a workspace and a trial subscription, Core's Google sign-in is a web redirect that needs a server secret, and Core has no Sign in with Apple, which the App Store requires when Google is offered. The consumer app (Molterra Data) needs Apple, Google and email sign-in for people who have no Core account, and Core is not to be changed for it.

## Decision

The consumer API verifies three sign-ins itself and issues a consumer session that lasts 30 days or until sign-out. A Core sign-in can be repeated silently every 15 minutes; an Apple sheet or an emailed code cannot, so these sessions are longer.

- **Apple and Google:** the app uses the native sign-in sheet and sends the ID token once. The API checks the RS256 signature against the provider's published keys, then issuer, audience (our bundle ID or iOS client ID) and expiry. No client secret is needed and the token is never stored.
- **Email:** the API emails a six-digit code that lasts 10 minutes, allows five wrong guesses and works once.
- **What is stored:** `participant_identities` holds the issuer and a keyed digest (HMAC-SHA-256 under `SIGN_IN_DIGEST_KEY`) of the provider account ID or the email address. The database holds no provider account ID, email address, token or code.

The Core route (`POST /v1/session`) stays until the consumer app no longer uses it; this proposal would supersede ADR 0002 for the consumer app only. Until that decision, Core is the default and the synthetic pilot needs explicit activation.

## Consequences

- A person who signs in with Apple and later with Google or email gets separate accounts. Linking them needs a design of its own.
- Rotating or losing `SIGN_IN_DIGEST_KEY` disconnects every Apple, Google and email account from its participant. It must be backed up like the database.
- Because no address is stored, the service cannot email a participant except in reply to a code request.
- Revoking access at Apple or Google does not end an open consumer session. It ends at sign-out, at account erasure or after 30 days. A stolen session token is usable for that long; only its SHA-256 digest is stored.
- Requesting a code is unauthenticated and sends email. The API limits it to one message per minute per address and 30 per rolling minute across the sender. The database counts delivery attempts including provider failures. The local server also limits each direct peer to 15 requests per minute. Native pilot sign-in requires a non-production loopback server. A future deployment needs limits at the network edge.
- For Apple the device creates a fresh random UUID and sends its SHA-256 digest as the request nonce. The API checks the signed digest and token age, then consumes the digest once across replicas. Google uses its own SDK flow.

## Alternatives considered

- Signing consumers in through Core: creates Meeting Notes workspaces and trials for consumers, has no Apple, and needs Core changes.
- Storing the email address: simpler support and account recovery, but adds another direct identifier. Optional account setup is separate from sign-in and never authorizes a Foundry export.
- A hosted identity service: fewer lines here, but one more processor of participant identity.
