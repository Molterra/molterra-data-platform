## What and why

<!-- What changes for a participant, an operator or the team? Link the issue. For a release-sensitive change, identify the rollout owner, stop signal and safe recovery path. -->

## Area

- [ ] iPhone app
- [ ] Consumer API
- [ ] Source intake
- [ ] Foundry / ontology
- [ ] AIP
- [ ] Privacy, governance or platform
- [ ] Product docs or ADR

## Data and consent

- [ ] No new stored, logged or synced field, **or** it is named in accepted consent terms and the privacy register is updated
- [ ] No change to what reaches Foundry, **or** [docs/foundry](../docs/foundry/README.md) is updated
- [ ] Database migrations are append-only entries in `packages/db/migrations.ts`. Existing migrations are preserved.

## Testing

<!-- Commands run and on which database. -->

## Human sign-off

Request two independent human reviewers with write access. Each reviewer submits their own **Approve** review on the latest commit using these two lines.

```text
Reviewed <the behavior, change or risk you inspected>
Verified <the test result, manual check or evidence you examined>
```

Re-request both reviews after pushing another commit. Resolve review conversations and check CI before merging. [Merge policy](https://github.com/Molterra/molterra-data-platform/blob/main/CONTRIBUTING.md#human-merge-sign-off)
