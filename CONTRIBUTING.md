# Contributing

Follow the [engineering and release policy](docs/release-governance.md) for two independent approvals on the latest head, CI, sensitive changes and production promotion. The [main protection runbook](docs/main-protection.md) records which requirements GitHub can enforce on this private repository.

1. **Find or open an issue** using a template, labelled with its area.
2. **Branch from `main`.** People use `<name>/<topic>`; agents use `devin/`, `codex/` or `claude/`. Never push to `main`.
3. **Keep the change focused.** Code, tests and the docs it affects go in the same PR.
4. **Run the checks locally** (see [onboarding](docs/onboarding.md)): typecheck, migrate, tests on PostgreSQL 16. For the iPhone app, `swift test --package-path ios` and `xcodegen generate --spec ios/project.yml`.
5. **Open a PR** with the template and request the relevant area owners and two eligible human reviewers.
6. **Squash merge** after CI passes, the current commit has two written human approvals, and the team has resolved every review conversation.

Decisions that are expensive to reverse get an [ADR](docs/adr/README.md). Anything touching consent, stored fields, Foundry markings or purposes needs the privacy owner's review. Read [AGENTS.md](AGENTS.md) for the full rule set.
