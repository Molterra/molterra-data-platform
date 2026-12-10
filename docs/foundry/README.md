# Palantir Foundry and AIP at Molterra

Start with the [runnable synthetic pilot](pilot.md) to test one consented purchase category, replay after erasure and an aggregate AIP summary. Its local mode runs on PostgreSQL 16. Its hosted mode requires a provisioned development stack. The broader ontology and production integration below are proposed.

## Why Foundry

Molterra's product is consented data. The value of a contribution depends on being able to prove, for every record and every derived table, who agreed to what, for which purpose and for how long. Foundry provides that as platform features rather than code we would have to write and audit ourselves:

| Need | Foundry capability | What it gives us |
| --- | --- | --- |
| One shared model of participants, consent, offers and contributions | **Ontology**: object types, links, actions, functions | A typed, versioned model the whole team, our TypeScript services and AIP all use. [Ontology SDK](https://www.palantir.com/docs/foundry/ontology-sdk/overview) |
| Use data only for the purpose a participant agreed to | **Purpose-based access controls** | Access is granted to a purpose with a recorded rationale, not to a person. [Protecting sensitive data](https://www.palantir.com/docs/foundry/security/protecting-sensitive-data) |
| Restrictions that follow the data | **Markings** | Mandatory controls that propagate to every derived dataset, so a research table built from consumer data inherits its restrictions. |
| Erasure and retention that reach copies | **Data Lifetime, lineage-aware deletion** | Deletion policies applied through lineage, not only to the source table. [Deletion policies](https://www.palantir.com/docs/foundry/data-lifetime/creating-a-deletion-policy) |
| Evidence for partners, buyers and counsel | **Lineage and audit** | Who read what, and where every derived row came from. |
| AI on sensitive data without copying it out | **AIP** (Logic, Agents) on the Ontology | Models run inside the same access controls as the data. [AIP Logic](https://www.palantir.com/docs/foundry/logic/getting-started) |
| Typed access from our TypeScript code | **OSDK for TypeScript** (`@osdk/client`) | Generated types for our objects and actions; read-time row and property security enforced by Foundry. [OSDK for TypeScript](https://palantir.github.io/osdk-ts/overview) |

## Where Foundry stops

- **Not the transaction engine.** Offers, decisions, credits and sessions stay in the consumer Postgres. Foundry receives a record only after the transaction commits. [ADR 0003](../adr/0003-postgres-operational-foundry-ontology.md)
- **Not reachable from the app.** The iPhone app never holds a Foundry token. [ADR 0005](../adr/0005-app-never-calls-foundry.md)
- **Not a wider collection channel.** Foundry receives exactly the fields named in accepted terms, plus the consent metadata needed to enforce them.

## Documents

| Document | Contents |
| --- | --- |
| [ontology.md](ontology.md) | Object types, links, actions and how we define them in code |
| [data-flow.md](data-flow.md) | How records reach Foundry, how consent travels with them, and how deletion propagates |
| [access.md](access.md) | Projects, markings, purposes, service users and environments |
| [aip.md](aip.md) | What AIP will do for us, guardrails and evaluation |

## What we need to connect a stack *(needs stack)*

1. Foundry stack URL and an administrator on our side.
2. Separate Foundry spaces or projects for development and production.
3. A Developer Console application for the TypeScript services, with a service user and OAuth client credentials scoped to the consumer project. Credentials go in the host secret store, never in the repository or the app.
4. Markings and purposes created by the administrator, matching [access.md](access.md).
5. A stream dataset for each record type in [data-flow.md](data-flow.md).
