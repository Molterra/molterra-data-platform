# Palantir Foundry and AIP at Molterra

Start with the [worked example from an iPhone submission to a stored research answer](submission-to-answer.md). It follows one `groceries` decision into an Ontology object, counts it in a fixed research week, shows exactly what the agent receives, and follows the saved answer through approval and erasure. You can reproduce the example's count locally with PostgreSQL.

**Implementation status.** The participant API and Postgres transaction exist today. The Foundry outbox, publisher, datasets, Ontology, scheduled question, agent and answer Actions are proposed. This repository has no connected Foundry stack. The JSON and object names in these guides describe the design and its acceptance criteria.

## Who owns each write

| Write | Owner | Durable result |
| --- | --- | --- |
| Participant accepts an offer | TypeScript service and consumer Postgres | Issued terms, decision, retained category and balanced simulated credit. The proposed extension adds a sync reference in the same transaction. |
| A valid, committed grant reaches research | Server-side sync worker, then a Foundry pipeline | Marked datasets back indexed `ConsentGrant` and `Contribution` objects. The worker can retry independently of payout. |
| A complete research week is ready | Foundry research workflow | A `ResearchQuestion` binds one approved metric and UTC week. A deterministic calculation releases only the permitted aggregate to AIP. |
| AIP returns a draft | Trusted writer via an Ontology Action | A `ResearchAnswer` linked to the question and its evidence revision. A research reviewer controls approval for internal use. |
| An input expires or is erased | Postgres deletion role and Foundry governance workflow | The input loses eligibility. Dependent answers lose read access, and deletion is tracked through each affected store. |

## Design and operations

| To answer this question | Read |
| --- | --- |
| What happens to one actual API request? Why does it lead to one weekly answer? | [End-to-end walkthrough](submission-to-answer.md) |
| What goes on the wire? When does a stream record become a queryable object? | [Intake, sync and materialization](data-flow.md) |
| What are the primary keys, links, backing datasets and write paths? | [Ontology model and Actions](ontology.md) |
| What may each service, person and model see? | [Access, purposes and environments](access.md) |
| What wakes the agent, how do we check its answer, and where do we store it? | [AIP execution and writeback](aip.md) |
| How do we build and demonstrate the flow on a development stack? | [Implementation and verification runbook](pilot-runbook.md) |
| Can I reproduce the count and the suppression cases on my machine? | [Read-only SQL example](examples/weekly-groceries.sql) |

## Platform choices

The Ontology gives research a stable object identity across stream retries and a typed relationship between a contribution and its grant. The object backend indexes mapped backing datasets. Actions can create and modify Foundry-owned objects such as a research answer. Postgres continues to resolve the participant's consent, retention deadline and credit. [Object backend](https://www.palantir.com/docs/foundry/object-backend/overview) · [Ontology Actions](https://www.palantir.com/docs/foundry/action-types/overview) · [Ownership decision](../adr/0003-postgres-operational-foundry-ontology.md)

A published agent can receive work from an automated workflow. Molterra supplies a narrowly scoped result, validates the returned draft, then reads the approved answer through an authorized internal path. An app-facing use would require a separately scoped consumer API endpoint. The iPhone communicates only with Molterra's API. [Agent Stack](https://www.palantir.com/docs/foundry/aip/agent-stack) · [Server-side access decision](../adr/0005-app-never-calls-foundry.md)

Foundry offers markings, restricted views and lineage-aware dataset retention. The design must configure access on each read surface, carry consent into derived values, and separately account for Action edits and agent sessions. The development rehearsal includes measuring how long it takes to remove a value from each place it was held. [Access control propagation](https://www.palantir.com/docs/foundry/security/access-control-propagation) · [Data Lifetime](https://www.palantir.com/docs/foundry/data-lifetime/overview)
