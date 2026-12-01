# 0001. Consumer screens in the existing iPhone app; one TypeScript backend

- Status: Accepted
- Date: 2026-11-30
- Deciders: Arjun Mathur

## Context

The repository had two clients: the native SwiftUI Molterra app (brought in from Core) and an Expo prototype of the offer and consent flow.

## Decision

Consumer screens ship inside the existing Molterra iPhone app (`ios/`). All consumer server code (offers, consent, credits, source intake, retention, Foundry sync) is TypeScript in this repository, with its own PostgreSQL. The Expo app remains a prototype and offline preview.

## Consequences

- One App Store listing and release process.
- Native consumer screens need macOS for development and CI.
- Server work stays in one language and one codebase.

## Alternatives considered

- A separate consumer app: a second listing, sign-in and release process for the same participants.
- Shipping the Expo app: duplicates the native app's sign-in and design system.
