# Contributing

Follow the [engineering and release policy](docs/release-governance.md) for two independent approvals on the latest head, CI, sensitive changes and production promotion. The [main protection runbook](docs/main-protection.md) records which requirements GitHub can enforce on this private repository.

1. **Find or open an issue** using a template, labelled with its area.
2. **Branch from `main`.** People use `<name>/<topic>`; agents use `devin/`, `codex/` or `claude/`. Never push to `main`.
3. **Keep the change focused.** Code, tests and the docs it affects go in the same PR.
4. **Run the checks locally** (see [onboarding](docs/onboarding.md)): typecheck, migrate, tests on PostgreSQL 16. For the iPhone app, `swift test --package-path ios` and `xcodegen generate --spec ios/project.yml`.
5. **Open a PR** with the template and request the relevant area owners and two eligible human reviewers.
6. **Squash merge** after CI passes, the current commit has two written human approvals, and the team has resolved every review conversation.

Decisions that are expensive to reverse get an [ADR](docs/adr/README.md). Anything touching consent, stored fields, Foundry markings or purposes needs the privacy owner's review. Read [AGENTS.md](AGENTS.md) for the full rule set.

The [PR security guide](docs/pr-security.md) covers Greptile, secret scanning, dependency alerts, private-repository merge settings and the YC offers that fund them.

## Human merge sign-off

Every PR into `main` requires two different people with write, maintain or admin access to review the current commit. The author is ineligible. Include the responsible area owner among the reviewers. When that owner is the author, request two other qualified reviewers, including someone familiar with the affected area. The privacy owner reviews changes to consent, storage, markings or purposes.

Each reviewer opens **Files changed → Review changes**, writes what they reviewed and how they verified it on separate lines, selects **Approve**, and submits. GitHub records the reviewer's identity and commit. A reviewer might write the following.

```text
Reviewed the duplicate-delivery path and its interaction with erasure.
Verified the PostgreSQL replay test still returns zero eligible contributions.
```

The second reviewer writes their own evidence. A new commit requires both reviewers to approve again. Resolve all conversations and address outstanding requests for changes. The **Two human sign-offs** check reads GitHub's review records, their commit IDs and the current collaborators. Agent findings, author checkboxes and ordinary PR comments contribute zero approvals.

The check executes the verifier from the target branch’s exact base commit. PR #30 introduces it using a checksum-pinned copy and requires the same two human approvals. Removing the verifier from a PR fails the check.

The current private-repository plan makes the merge decision a maintainer responsibility. Check **Two human sign-offs**, the sign-off comments on the latest commit, and CI immediately before merging. On a plan that supports protected branches, require two approving reviews, dismiss stale approvals on new commits, require resolved conversations and the **Two human sign-offs** check, and apply the rules to administrators. Review changes to the checker and its workflow as changes to the merge policy.
