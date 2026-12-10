# Molterra Data Platform

This repository contains the TypeScript foundation for Molterra's consumer contribution app. The first pilot asks for one purchase category for Molterra's own research. A participant sees the field, recipient, purpose, retention, expiry and reward before approving. The current phone and database demos use synthetic offers and simulated USD credits.

New to the team? Start with the [documentation map](docs/README.md): product overview, system overview, how we use Palantir Foundry and AIP, decision records, team ownership and onboarding.

For privacy, read the [privacy and security register](docs/privacy-security-register.md) for source restrictions, tested controls, open work before live use, and the Vanta and Rhymetec evaluation.

## Try the participant MVP design

Open the [redesigned iPhone prototype](design/participant-mvp/prototype.html) in a browser after cloning the repo. Start at Services, link the sample merchant and open **Find offers**. Try declining an offer, then accepting one and finding its receipt. The [design guide](design/participant-mvp/README.md) includes the screen overview and Figma import instructions. The [four-app design audit](docs/product/ios-design-audit.md) explains the artwork, layout, navigation and consent decisions.

The [shared Figma file](https://www.figma.com/design/Vbc5F6XbnaFci35dIHwWHL/Molterra-Participant-MVP) still shows the previous visual design. Its second page contains the study object model and release roadmap. The [MVP roadmap](docs/product/mvp-roadmap.md) connects each milestone to its [GitHub issues](https://github.com/Molterra/molterra-data-platform/milestone/1) and [acceptance cases](docs/product/mvp-test-matrix.md). The [participant graph](docs/foundry/participant-graph.md) includes the JSON contract and a synthetic example.

## Work on the native iPhone app

Edit the iPhone app in `ios/Molterra/`. Open the checked-in Xcode project and choose **Molterra** to develop with sample data, or **MolterraStore** to archive the same code for the existing Molterra app on TestFlight. GitHub verifies the release identity and saves a device archive for each app change merged to `main`. [Native development and TestFlight setup](ios/README.md)

## Run the Expo contribution prototype

Install Node 24.12 or later and run:

```sh
npm ci
npm run mobile
```

Open the offline preview on an iOS simulator with the Expo client matching the app's SDK. The offer inbox works independently of push permission. The Expo preview is offline only. The participant API that the iPhone app calls with a Core sign-in is described in [Consumer API](docs/consumer-api.md). [Development setup](docs/development.md)

## Repository map

| Path | Responsibility |
| --- | --- |
| `ios` | Native SwiftUI iPhone app, XcodeGen project and tests |
| `apps/mobile` | Expo prototype for the consumer offer and consent flow |
| `apps/api` | Participant API (Core sign-in verification, offer inbox, decisions and credits) and the Square webhook intake service |
| `packages/db` | PostgreSQL migrations, consent decisions, accepted fields and balanced reward credits |
| `packages/sources` | Source adapters: Square signature check, completed-purchase filter and keyed references ([intake](docs/square-intake.md)) |
| `packages/analytics` | Closed event schema, optional PostHog delivery and dashboard provisioning |
| `scripts/database.ts` | Migration, retention and delivery commands |
| `.github/workflows/foundation.yml` | Type checking, real PostgreSQL tests and iOS bundle export |
| `docs/foundry` | Planned Palantir Foundry ontology, data flow, access and AIP design |
| `docs/adr` | Architecture decision records |

Use the architecture and source research to decide which integrations to build next. The local demos exercise the receipt-ready offer journey. Real merchant events, APNs delivery, external payouts and buyer data access are later milestones. [Architecture and pilot decisions](docs/architecture.md) · [iPhone data sources](docs/ios-sources.md) · [Analytics](docs/analytics.md)
