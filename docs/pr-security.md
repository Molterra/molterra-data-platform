# Pull request security

The participant mockup is reviewed in [PR #25](https://github.com/Molterra/molterra-data-platform/pull/25). Its editable source is in `design/participant-mvp/`. The shipped SwiftUI app is in `ios/`. A change to the design preview can still introduce executable JavaScript through the offline HTML or the packaged Figma plugin.

## What to review before merging

| Check | Reviewer action |
| --- | --- |
| Contributor intake tests | Inspect typecheck, migrations, PostgreSQL tests and the Expo iOS export. Native iPhone changes also run the separate Swift and iPhone UI job. |
| Scan commits for secrets | Gitleaks scans every commit introduced by the PR, including credentials removed in a later commit. Pushes to main scan its history. The job also opens every distinct version of the Figma ZIP in the reviewed history and the version at the tip, including packages replaced or deleted before review. The job uses a checksum-pinned CLI, a read-only token and no external scanning service. Findings stay out of logs and artifacts. |
| Greptile | Enable only this repository in the GitHub App and the Greptile dashboard, then wait for indexing. The checked-in configuration requests Base reviews of drafts, opened PRs and updates. Check the actual review on the current commit. For an existing open PR, comment `@greptileai` after setup. For a draft, use `@greptileai review this draft`. Automated approvals are off. [Configuration](../.greptile/config.json) · [Greptile setup](https://www.greptile.com/docs/quickstart) · [Review commands](https://www.greptile.com/docs/code-review/developer-essentials) |
| Human review | The area owner reviews changes to consent, authorization, payments, logs, CI and release artifacts. Check changes to workflow permissions and reviewer configuration as carefully as application code. Assign a second authorized owner before requiring code-owner approval on the current sole owner’s own PRs. [Team and ownership](team.md) |

GitHub reported that main was unprotected on December 10, 2026. Its private-repository protection endpoint returned a plan restriction. Existing CI can report failures while a user with write access can still merge. Once a compatible plan is active, require pull requests and the always-running **Contributor intake tests** and **Scan commits for secrets** checks. Enable required human review when each author has an independent eligible reviewer. The native iPhone workflow runs only on changes to its paths. [GitHub branch protections](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches)

## Handling findings

Dependabot alerts and security-update PRs are enabled in this repository. The weekly policy also checks npm dependencies and GitHub Actions. A security fix still goes through PR review. Check the [private alert list](https://github.com/Molterra/molterra-data-platform/security/dependabot) for the affected scope and whether a compatible fix is available.

If a secret check fails, inspect the affected range on a trusted machine with Gitleaks 8.30.1 and redaction enabled. The main-history check exempts one exact commit, line and rule for a verified legacy UserDefaults preference name in a Swift test. If a real credential was committed, revoke or rotate it at its issuer and report the location privately to the repository owner. Keep raw values out of PRs, issues and chat. [Gitleaks CLI](https://github.com/gitleaks/gitleaks)

In Greptile, keep automatic enrollment of new repositories off. Inspect the selected repository and team before enabling reviews. The **Help us improve Greptile** switch applies to every repository in the Greptile workspace. A workspace owner can turn it off under Data & Privacy. This repository-only rollout leaves that shared setting as configured. Cloud indexing stores an encrypted source cache while repository access is active. Check the credit balance and overage settings before turning on recurring paid usage. The app requests write access to contents, workflows and PRs. [GitHub App permissions](https://api.github.com/apps/greptile-apps) · [Greptile security and privacy](https://www.greptile.com/security)

## YC deals worth using

Verified against Bookface on December 10, 2026. Molterra is W27. Its Greptile billing ledger confirmed receipt of 10,000 current-batch credits expiring December 10, 2027, with automatic recharge off. The other offers below are planning amounts. The billing owner should check existing grants and contracts before redemption.

| Order | Offer | What it buys the team |
| --- | --- | --- |
| 1. Greptile | 10,000 credits for current-batch companies or 5,000 for alumni, valid for 12 months. Bookface prices a standard review at one credit. Redeeming moves a Free or trial team to Pro. [Current batch](https://bookface.ycombinator.com/deals/2055) · [Alumni](https://bookface.ycombinator.com/deals/4042) | Use one review provider on the platform repo first. Check a real review on the mockup and a consent or ledger change before adding other repos or paid products. |
| 2. GitHub for Startups | $10,000 toward eligible Enterprise Cloud products for up to 12 months, including Advanced Security and Actions. Prior startup grants and recent Enterprise use affect eligibility. Standard billing starts when credits end. [Bookface](https://bookface.ycombinator.com/deals/1207) · [Eligibility and billing](https://github.com/enterprise/startups) | Solves the immediate private-repo merge enforcement gap and can fund code scanning and push protection. Compare the renewal cost with GitHub Team if branch protection is the only paid feature needed. |
| 3. Sentry | Spring, Summer and Fall 2026 and Winter 2027 receive $50,001 for 24 months. Earlier batches receive $5,000 for 24 months. One deal per YC company. [Bookface](https://bookface.ycombinator.com/deals/131) | Use during device QA. Verify a synthetic crash report and disable payloads, screenshots and replay that could capture participant data before any live rollout. |
| 4. Drata | Molterra already uses Drata. Its listing offers $5,000 off annual list price in each of the first two years. Confirm whether the current contract qualifies. [Bookface](https://bookface.ycombinator.com/deals/1283) | Keep existing evidence in one place. Revisit Vanta or Rhymetec when a buyer requires work outside the current contract. [Vendor comparison](privacy-security-register.md#vendor-options) |

The [team's broader 29-deal inventory](https://github.com/Molterra/molterra-data-platform/pull/27) covers hosting, engineering, sales, compliance and operations.
