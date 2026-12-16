# 0006. Give Molterra Data its own iPhone app identity

- Status: Proposed
- Date: 2026-12-16
- Deciders: Product lead and iPhone release owner

## Context

The existing store product manages meeting recordings and accounts. The consumer product asks for participation in a purchase study. Delivering this as an update would change the purpose of the installed app for existing customers.

## Decision

Supersede only the single-app and listing portion of [ADR 0001](0001-one-app-typescript-backend.md). Build **Molterra Data** with the separate `MolterraConsumer` scheme and bundle ID `co.molterra.consumer`. Use a new App Store Connect record on the same Apple team. Keep `MolterraStore` and `co.molterra.ios` for Meeting Notes.

## Consequences

- Keep one repository and Xcode project. Both products use the Molterra brand assets. Consumer code, permissions, app storage, release version, tester group and signing profile stay separate.
- The first consumer build is a session-only synthetic study. It ships without Core settings, a login or a connection to the participant service. It cannot import the other app’s session or recordings.
- Retain the TypeScript service and PostgreSQL boundary from ADR 0001. The authenticated pilot still depends on [ADR 0002](0002-core-sign-in.md), a dedicated consumer session, sign-out isolation and participant deletion tests.
- [Apple setup and release gates](../ios/consumer-testflight.md) require explicit verification against the consumer record before distribution.

## Alternatives considered

Reusing the store scheme would route uploads to the existing product. Releasing the Expo prototype would duplicate the team’s native development workflow.
