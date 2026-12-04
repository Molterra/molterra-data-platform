# 0004. Define the Foundry ontology in TypeScript

- Status: Proposed
- Date: 2026-12-01
- Deciders: Arjun Mathur

## Context

Seven engineers will change the ontology. Changes made only in a UI are hard to review alongside the code that depends on them.

## Decision

Define object types, links and actions in `packages/ontology/.ontology/ontology.mts` with `@osdk/maker`, commit the compiled IR, and review ontology changes in PRs. Use its local mock server for tests. Pin exact versions. [Ontology as code](https://palantir.github.io/osdk-ts/ontology-as-code)

## Consequences

- Ontology changes are reviewed with the code that uses them, and tests run without a stack.
- The tooling is pre-1.0 and experimental, so upgrades need care.
- Deploying the IR to a stack is a separate administrator step.

## Alternatives considered

- Ontology Manager only: no code review, no local tests.
- Waiting for a stack before modelling: delays sync and API work that can proceed against the mock.
