<img src=".github/assets/molterra-logo.png" alt="Molterra" width="64" height="64">

# Molterra Data Platform

Molterra’s iPhone app lets people choose which data to contribute. The first pilot asks for a single purchase category for Molterra’s own research. Before deciding, participants see the exact field, who will receive it, how it will be used, how long it will be kept, when the offer expires, and what it pays.

The development pilot uses synthetic offers and simulated USD credits. The native account, Square and consent-gated Foundry paths support local testing. Live merchant events and push delivery require provisioning. External payouts and buyer access remain later milestones. [Pilot milestones](docs/architecture.md#pilot-decisions-and-evidence)

[Product overview](docs/product/overview.md) · [Architecture](docs/architecture.md) · [Privacy and security](docs/privacy-security-register.md) · [Team onboarding](docs/onboarding.md)

## Develop the iPhone app

Open [Connections](docs/ios/consumer-onboarding.md#automatic-receipt-reminders) to pair a store, choose an iCloud Drive folder or enable optional receipt reminders after longer stops at shops and restaurants.

Use [Shortcuts on iPhone](docs/ios/shortcut-rules.md) for a reminder after a selected app notification, a booking, a saved screenshot or an assistant session. The guide covers iOS 27 triggers and alternatives for earlier versions.

Try [offer alerts and private history](docs/ios/offer-alerts.md) for a screenshot, booking confirmation, Mail rule, Wallet tap or paired store checkout. Only the purchase category you approve enters the study.

Open [ios/Molterra.xcodeproj](ios/Molterra.xcodeproj) in Xcode. Select **MolterraConsumer** and run on an iPhone simulator. Open [AI check-ins](docs/ios/consumer-onboarding.md#ai-check-ins) for an optional Siri and Shortcuts reminder. Use **Connect** to [choose a receipt folder or pair a participating store](docs/ios/consumer-onboarding.md#sources-and-shopping-chat). Use **Sample checkout** to try a fictional checkout, then approve or decline a sample offer. You can remove the category in Privacy while retaining the simulated credit. The session resets on quit.

[Molterra Data and TestFlight](docs/ios/consumer-testflight.md) use a separate bundle from Meeting Notes. Reserve **MolterraStore** for the existing product. [Build instructions](ios/README.md) · [Decision record](docs/adr/0006-consumer-app-identity.md) · [Participant API for the connected pilot](docs/consumer-api.md)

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
| [scripts/database.ts](scripts/database.ts) | Migration, retention, and delivery commands |
| [Foundation CI](.github/workflows/foundation.yml) | Type checking, PostgreSQL tests, and iOS bundle export |
| [Foundry and AIP](docs/foundry/README.md) | Planned ontology, data flow, access controls, and research summaries |
| [Decision records](docs/adr/README.md) | Architecture decisions and their rationale |

The [documentation map](docs/README.md) also covers team ownership, [iPhone data sources](docs/ios-sources.md), [Square intake](docs/square-intake.md), and [analytics](docs/analytics.md).
