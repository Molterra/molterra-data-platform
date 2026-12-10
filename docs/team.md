# Team and ownership

Molterra's consumer team is planned at seven people. Each area has one owner who reviews changes to its paths and is accountable for its runbooks. Until people join, Arjun Mathur owns every area. When someone joins, add them here and in [`.github/CODEOWNERS`](../.github/CODEOWNERS) in the same PR.

| Area | Responsibilities | Paths | Owner |
| --- | --- | --- | --- |
| Product lead | Roadmap, pilot terms, decision records, partner and counsel liaison | `docs/product/`, `docs/adr/`, `docs/roadmap.md` | Arjun Mathur |
| iPhone app | Consumer screens in SwiftUI, sign-in, inbox, TestFlight | `ios/` | Open role (Arjun Mathur) |
| Consumer API | Sessions, offers, decisions, credits, API contract | `apps/api/`, `packages/contracts/` | Open role (Arjun Mathur) |
| Source intake | Merchant adapters, event filtering, source health | `apps/merchant/`, `packages/sources/`, `apps/api/sources.ts`, `docs/square-intake.md` | Open role (Arjun Mathur) |
| Foundry and ontology | Ontology as code, sync worker, Foundry pipelines | `packages/ontology/`, `packages/foundry-sync/`, `docs/foundry/` | Open role (Arjun Mathur) |
| AIP | Logic functions, agents, evaluations | `docs/foundry/aip.md`, Foundry AIP resources | Open role (Arjun Mathur) |
| Privacy, data governance and platform | Consent rules, retention, erasure, database roles, CI, environments | `packages/db/`, `docs/privacy-security-register.md`, `.github/` | Open role (Arjun Mathur) |

## Working agreements

- Every change goes through a PR with at least one review from the owner of each touched area.
- A change that crosses the app, the API and Foundry starts with a short design note or ADR.
- Changes to consent terms, stored fields, markings or purposes need the privacy owner's review.
- Each area keeps its docs current in the same PR as the code.
- Agents (Devin, Codex, Claude) follow [AGENTS.md](../AGENTS.md) and are reviewed like any contributor.
