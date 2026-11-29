# Molterra Data Platform

This repository contains the TypeScript foundation for Molterra's consumer contribution app. The first pilot asks for one purchase category for Molterra's own research. A participant sees the field, recipient, purpose, retention, expiry and reward before approving. The current phone and database demos use synthetic offers and simulated USD credits.

Start with the [privacy and security register](docs/privacy-security-register.md) for source restrictions, tested controls, open work before live use, and the Vanta and Rhymetec evaluation.

## Work on the native iPhone app

The [SwiftUI app](ios/) is the editable source for adapting the existing Molterra iPhone experience to the consumer product. Generate its Xcode project and run the Molterra scheme on an iPhone simulator. The default Debug run opens the existing workspace screens with sample data. [Native build instructions and source revision](ios/README.md)

## Run the Expo contribution prototype

Install Node 24.12 or later and run:

```sh
npm ci
npm run mobile
```

Open the offline preview on an iOS simulator with the Expo client matching the app's SDK. The offer inbox works independently of push permission. For a database-backed run, start `npm run demo:api` with a disposable local `DATABASE_URL`. In a second terminal run `EXPO_PUBLIC_DEMO_MODE=database npm run mobile -- --localhost` and open the iOS simulator. The review screen reads its terms from the API and reloads the recorded decision after a reconnect. [Development setup](docs/development.md)

## Repository map

| Path | Responsibility |
| --- | --- |
| `ios` | Native SwiftUI iPhone app, XcodeGen project and tests |
| `apps/mobile` | Expo prototype for the consumer offer and consent flow |
| `apps/api` | Loopback HTTP API for the synthetic simulator |
| `packages/db` | PostgreSQL migrations, consent decisions, accepted fields and balanced reward credits |
| `packages/analytics` | Closed event schema, optional PostHog delivery and dashboard provisioning |
| `scripts/database.ts` | Migration, retention and delivery commands |
| `.github/workflows/foundation.yml` | Type checking, real PostgreSQL tests and iOS bundle export |

Use the architecture and source research to decide which integrations to build next. The local demos exercise the receipt-ready offer journey. Real merchant events, APNs delivery, external payouts and buyer data access are later milestones. [Architecture and pilot decisions](docs/architecture.md) · [iPhone data sources](docs/ios-sources.md) · [Analytics](docs/analytics.md)
