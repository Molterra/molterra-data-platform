<img src=".github/assets/molterra-logo.png" alt="Molterra" width="64" height="64">

# Molterra Data Platform

Molterra’s iPhone app lets people choose which data to contribute. The first pilot asks for a single purchase category for Molterra’s own research. Before deciding, participants see the exact field, who will receive it, how it will be used, how long it will be kept, when the offer expires, and what it pays.

The development pilot uses synthetic offers and simulated USD credits. Merchant events, push delivery, external payouts, and buyer access are later milestones. [Pilot milestones](docs/architecture.md#pilot-decisions-and-evidence)

[Product overview](docs/product/overview.md) · [Architecture](docs/architecture.md) · [Privacy and security](docs/privacy-security-register.md) · [Team onboarding](docs/onboarding.md)

## Develop the iPhone app

Open `ios/Molterra.xcodeproj` in Xcode. Choose the **Molterra** scheme to develop with sample data or **MolterraStore** to archive the app for TestFlight. Both schemes use the SwiftUI source in `ios/Molterra/`. GitHub verifies the release identity and saves a device archive for each app change merged to `main`. [Native development and TestFlight](ios/README.md)

The native app uses Core sign-in to access the participant API. Participants can open the offer inbox even when push notifications are disabled. [Consumer API](docs/consumer-api.md)

## Run the offline Expo prototype

With Node.js 24.12 or later installed, start the prototype from the repository root.

```sh
npm ci
npm run mobile
```

Open it on an iOS simulator with the Expo client that matches the app’s SDK. The prototype lets you review an offer, approve or decline it, and see the simulated credit after approval. [Development setup](docs/development.md)

## Repository map

| Location | Contents |
| --- | --- |
| [ios](ios) | Native SwiftUI app, Xcode project, and tests |
| [apps/mobile](apps/mobile) | Offline Expo prototype for offers and consent |
| [apps/api](apps/api) | Participant sign-in, offer inbox, decisions, credits, and Square webhook intake |
| [packages/db](packages/db) | PostgreSQL migrations, consent records, contributed fields, and reward ledger |
| [packages/sources](packages/sources) | Square signature verification, purchase filtering, and keyed event references |
| [packages/analytics](packages/analytics) | Content-free event schema, optional PostHog delivery, and dashboards |
| [packages/foundry-sync](packages/foundry-sync) | Synthetic purchase-category projection, erasure replay, and AIP summary evaluation ([run the pilot](docs/foundry/pilot.md)) |
| [scripts/database.ts](scripts/database.ts) | Migration, retention, and delivery commands |
| [Foundation CI](.github/workflows/foundation.yml) | Type checking, PostgreSQL tests, and iOS bundle export |
| [Foundry and AIP](docs/foundry/README.md) | Planned ontology, data flow, access controls, and research summaries |
| [Decision records](docs/adr/README.md) | Architecture decisions and their rationale |

The [documentation map](docs/README.md) also covers team ownership, [iPhone data sources](docs/ios-sources.md), [Square intake](docs/square-intake.md), and [analytics](docs/analytics.md).
