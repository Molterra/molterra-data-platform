# 0002. Participants sign in with Core; the API verifies through Core's API

- Status: Accepted
- Date: 2026-11-30
- Deciders: Arjun Mathur

## Context

The iPhone app already signs users in with Molterra Core. The consumer backend must know who the participant is without coupling to Core's data.

## Decision

The app sends its Core access token once to `POST /v1/session`. The API verifies it with Core's `/me` endpoint, links the Core user to a consumer participant ID, and issues a 15-minute consumer session. This service never reads Core's database, never holds Core's server secrets, and never stores Core access tokens. Development uses a local Core stand-in until Core's API is deployed.

## Consequences

- Revoking a Core sign-in takes effect within one consumer session lifetime.
- A Core outage blocks new sign-ins, not reads in an existing session.
- Production consumer sign-in depends on Core's API being deployed.
- Foundry and analytics see only the consumer participant ID, never Core's user ID.

## Alternatives considered

- Reading Core's session table: couples the databases and widens access to Core data.
- Sharing Core's signing secret: a compromise of either service compromises both.
