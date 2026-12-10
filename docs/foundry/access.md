# Foundry access, markings and environments

Status: **proposed**; the administrator creates these once we have a stack.

## Environments

| Environment | Foundry project | Data | Who |
| --- | --- | --- | --- |
| Development | `molterra-consumer-dev` | Synthetic only | Engineering |
| Production | `molterra-consumer` | Real consented records | Named roles below |

Real participant data never enters development. CI and local work use the mock server.

## Markings

| Marking | Applied to | Effect |
| --- | --- | --- |
| `consumer-contribution` | Every dataset built from participant records | Only members with the marking can read; propagates to derived data |
| `consumer-identity` | Datasets with `studyParticipantId` or links back to it | Restricts linkable records. Require the matching study and purpose in addition to this marking. The global identity bridge stays in Postgres. |

## Purposes

Each purpose matches a `purpose` value in consent terms. Access to production data is granted to a purpose, with a written rationale, for a limited time.

| Purpose | Matches terms purpose | Typical user |
| --- | --- | --- |
| `molterra-product-research` | The pilot purpose | Research |
| `consumer-operations` | Retention, erasure, source health | Operations, on call |

A new purpose needs new consent terms first. Foundry never widens what a participant agreed to.

## Service identities

| Identity | Scope | Used by |
| --- | --- | --- |
| `consumer-sync` service user | Write to consumer streams only | `foundry-sync` worker |
| `consumer-api` service user | Read AIP outputs and offer designs through the OSDK | Consumer API |

Credentials live in the host's secret store and are rotated on exposure. They never appear in the iPhone app, Expo bundle, logs or this repository.
