# Molterra Data Platform

This repository contains the TypeScript foundation for Molterra's consumer contribution app. The first pilot asks for one purchase category for Molterra's own research. A participant sees the field, recipient, purpose, retention, expiry and reward before approving. The current phone and database demos use synthetic offers and simulated USD credits.

New to the team? Start with the [documentation map](docs/README.md): product overview, system overview, how we use Palantir Foundry and AIP, decision records, team ownership and onboarding.

For work on purchases, notifications and screenshots, start with the [signal capture guide](docs/product/signal-capture.md). It covers which sources can trigger an offer, what stays on the phone or at the merchant, and how to measure missed events.

For privacy, read the [privacy and security register](docs/privacy-security-register.md) for source restrictions, tested controls, open work before live use, and the Vanta and Rhymetec evaluation.

## Work on the native iPhone app

Edit the iPhone app in `ios/Molterra/`. Open the checked-in Xcode project and choose **Molterra** to develop with sample data, or **MolterraStore** to archive the same code for the existing Molterra app on TestFlight. GitHub verifies the release identity and saves a device archive for each app change merged to `main`. [Native development and TestFlight setup](ios/README.md)

## Run the Expo contribution prototype

Install Node 24.12 or later and run:

```sh
npm ci
npm run mobile
```

Open the preview on an iOS simulator with the Expo client matching the app's SDK. Its synthetic offer inbox works offline. The TypeScript participant API supports Core sign-in, offer decisions and credits. Wiring the native iPhone inbox to that API is a later milestone. [Consumer API](docs/consumer-api.md) · [Development setup](docs/development.md)

## Repository map

| Path | Responsibility |
| --- | --- |
| `ios` | Native SwiftUI iPhone app, XcodeGen project and tests |
| `apps/mobile` | Expo prototype for the consumer offer and consent flow |
| `apps/merchant` | Merchant-operated Square webhook endpoint. Verifies and filters provider payloads before forwarding signed references. |
| `apps/api` | Participant API (Core sign-in, inbox, decisions and credits) and intake for signed merchant references |
| `packages/db` | PostgreSQL migrations, consent decisions, accepted fields and balanced reward credits |
| `packages/sources` | Merchant-side Square projection and the signed reference contract used by both services. [Square intake](docs/square-intake.md) |
| `packages/analytics` | Closed event schema, optional PostHog delivery and dashboard provisioning |
| `scripts/database.ts` | Migration, retention and delivery commands |
| `.github/workflows/foundation.yml` | Type checking, real PostgreSQL tests and iOS bundle export |
| `docs/foundry` | Planned Palantir Foundry ontology, data flow, access and AIP design |
| `docs/adr` | Architecture decision records |

Use the architecture and source research to decide which integrations to build next. The local demos exercise the receipt-ready offer journey. Real merchant events, APNs delivery, external payouts and buyer data access are later milestones. [Architecture and pilot decisions](docs/architecture.md) · [iPhone data sources](docs/ios-sources.md) · [Analytics](docs/analytics.md)
