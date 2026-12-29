# Architecture decision records

One file per decision that is expensive to reverse. Copy [0000-template.md](0000-template.md), take the next number, and open a PR. A decision is **Accepted** once the product lead approves the PR. To change one, write a new record that supersedes it; do not rewrite history.

| # | Decision | Status |
| --- | --- | --- |
| [0001](0001-one-app-typescript-backend.md) | Consumer screens in the existing iPhone app; one TypeScript backend | Accepted |
| [0002](0002-core-sign-in.md) | Participants sign in with Core; the API verifies through Core's API | Accepted |
| [0003](0003-postgres-operational-foundry-ontology.md) | Postgres for consent and money; Foundry for the ontology and analysis | Proposed |
| [0004](0004-ontology-as-code.md) | Define the Foundry ontology in TypeScript | Proposed |
| [0005](0005-app-never-calls-foundry.md) | The iPhone app never calls Foundry | Proposed |
| [0006](0006-consumer-app-identity.md) | Separate consumer iPhone app and listing, preserving the TypeScript backend | Proposed, supersedes part of 0001 on approval |
| [0007](0007-consumer-sign-in.md) | The consumer API verifies Apple, Google and email-code sign-ins itself | Proposed |
