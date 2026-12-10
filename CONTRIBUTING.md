# Contributing

1. **Find or open an issue** using a template, labelled with its area.
2. **Branch from `main`.** People use `<name>/<topic>`; agents use `devin/`, `codex/` or `claude/`. Never push to `main`.
3. **Keep the change focused.** Code, tests and the docs it affects go in the same PR.
4. **Run the checks locally** (see [onboarding](docs/onboarding.md)): typecheck, migrate, tests on PostgreSQL 16. For the iPhone app, `swift test --package-path ios` and `xcodegen generate --spec ios/project.yml`.
5. **Open a PR** with the template. CODEOWNERS requests reviews from each touched area.
6. **Merge** once CI passes and every owner approves. Squash merge.

Decisions that are expensive to reverse get an [ADR](docs/adr/README.md). Anything touching consent, stored fields, Foundry markings or purposes needs the privacy owner's review. Read [AGENTS.md](AGENTS.md) for the full rule set.

The [PR security guide](docs/pr-security.md) covers Greptile, secret scanning, dependency alerts, private-repository merge settings and the YC offers that fund them.
