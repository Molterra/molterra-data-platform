# Roadmap

| Step | Deliverable | Depends on | Status |
| --- | --- | --- | --- |
| 1 | Product, architecture, Foundry and team documentation; GitHub templates and ownership | | In progress |
| 2 | Participant-bound consumer API, Square intake, data governance | Step 1 | In review |
| 3 | Restructure folders to the target layout in [system-overview.md](system-overview.md), no behaviour change | Step 2 merged | Planned |
| 4 | `packages/ontology` (ontology as code, mock server) and `packages/foundry-sync` (outbox, tombstones), tested against the mock | Step 3 | Planned |
| 5 | Connect a Foundry development stack: service users, markings, purposes, streams, ontology deploy, deletion policy | Foundry access | Blocked on access |
| 6 | First AIP Logic function with an evaluation set | Step 5 | Planned |
| 7 | Consumer screens in the SwiftUI app against the consumer API | Step 2 merged; Core API deployed for production | Planned |
| 8 | First merchant pilot, then real rewards, then buyer access | See [architecture.md](architecture.md#pilot-decisions-and-evidence) | Later |
