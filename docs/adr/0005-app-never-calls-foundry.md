# 0005. The iPhone app never calls Foundry

- Status: Proposed
- Date: 2026-12-01
- Deciders: Arjun Mathur

## Context

The OSDK can run in clients. A Foundry token in an app bundle or on a device can be extracted, and consent checks would then be split across the app and the API.

## Decision

Only server-side TypeScript services hold Foundry credentials and use the OSDK. The iPhone app calls the consumer API only.

## Consequences

- One place enforces consent for everything the app sees.
- Anything from Foundry that the app shows needs an API endpoint.

## Alternatives considered

- Per-participant Foundry users and OSDK in the app: more identity plumbing, and participant-facing availability tied to Foundry.
