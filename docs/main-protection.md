# Protect the private `main` branch

**Last verified December 10, 2026.** `Molterra/molterra-data-platform` was private, the organization plan reported `free`, and GitHub returned `protected: false` for `main`. The branch protection and repository ruleset endpoints returned an HTTP 403 plan restriction to a repository administrator. Squash was already the repository's only enabled merge method. GitHub checks can report failures on this plan while a person with write access can still push to `main` or merge a failing PR.

**Owner action.** Enable GitHub Team for the **Molterra organization**, or activate an eligible Enterprise entitlement, while keeping the repository private. A personal Pro account does not change the organization’s entitlement. Confirm the actual seat count, billing cadence and any existing startup credit in organization billing before authorizing a purchase. An administrator can activate the baseline immediately after the entitlement becomes effective. A committed JSON file alone makes no change on GitHub. [Organization billing](https://github.com/organizations/Molterra/settings/billing) · [GitHub plans](https://github.com/pricing) · [Ruleset availability](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets)

## What the baseline enforces

| Control on `refs/heads/main` | Expected GitHub behavior |
| --- | --- |
| Required PR, squash only, linear history | Contributors push feature branches. GitHub updates `main` through a reviewed squash merge. Direct pushes, force pushes and branch deletion are blocked. |
| Two approving reviews | Reviewable changes dismiss stale approvals. Someone other than the last pusher must approve the latest reviewable push. All review conversations must be resolved. The team's separate human sign-off format and area-owner responsibilities are described below. |
| Strict required CI | `Contributor intake tests` must pass on an up-to-date candidate. A newer `main` can require an update, fresh CI and fresh review. The required check is bound to GitHub Actions, application ID `15368`, verified from a successful run in this repository. |
| Empty bypass list | The active rule applies to everyday merges by administrators, maintainers and integrations. People who can administer rules can also edit them. Limit that role and audit configuration changes. |

The baseline uses only the CI check already present on `main`. Anyone with elevated rights should use the same PR path for a hotfix. A separate operator can authorize a rollback of the deployed artifact while a corrective PR is in review. [Ruleset payload](../.github/rulesets/main.json) · [GitHub rule semantics](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets) · [Release process](release-governance.md)

## Activate once, then verify

Use an account with repository administration permission, authenticated `gh`, Bash and `jq`. Run this from a checkout containing the reviewed JSON. Have one administrator perform the installation at a time. Record the change window, the administrator, the resulting ruleset ID and the effective policies in the tracking PR. Existing classic branch protections and other repository or organization rules continue to apply.

Run read-only verification from the checkout root.

```sh
./scripts/protect-main.sh
```

After entitlement is active, an administrator can create the missing policy and verify it.

```sh
./scripts/protect-main.sh --apply
```

The verifier prints the ruleset ID and exits successfully only when the reviewed controls are active on `main`. It compares the repository rule with the checked-in policy and confirms GitHub reports that rule as effective on the branch. It accepts additional checks and stricter approval counts. A missing policy, mismatch, duplicate name or API error exits nonzero. `--apply` creates the named policy only when the repository ruleset list confirms it is absent. An existing rule is inspected in either mode. Review mismatches in repository Settings → Rules → Rulesets. [Verifier](../scripts/protect-main.sh) · [Rulesets on this repository](https://github.com/Molterra/molterra-data-platform/rules) · [GitHub REST endpoints for rules](https://docs.github.com/en/rest/repos/rules)

## Add each gate as its workflow lands

An administrator should edit **the existing ruleset ID** in Settings, leaving existing rules and any additional protections intact. For each row below, first demonstrate the job on a PR that changes relevant code and on a docs-only PR. Select the exact check name with **GitHub Actions** as the expected source. Compare the effective rules before and after saving, rerun the verifier above, and check the newly added entry using the readback command below. Update the versioned payload with each activated gate in a reviewed PR. Reapplying an older JSON file as a wholesale replacement could discard live protections.

| Gate | When it can be added globally |
| --- | --- |
| `Native iOS gate` | After the revised native workflow lands and its gate reports on all PRs. It must require the macOS job for native changes and positively determine that the native job was unnecessary for other changes. Keep the path-dependent macOS job itself out of the required list. |
| `Scan commits for secrets` | After [PR #30](https://github.com/Molterra/molterra-data-platform/pull/30) or its equivalent lands and passes on both example PRs. |
| `Code and workflow analysis` | As proposed in #30 its workflow has a top-level path filter. A docs-only PR can wait forever for a required check with that name. First make the workflow always report a stable result, including an explicit success for verified out-of-scope changes. Then test both example PRs and enable it. |
| Code-owner approval | Every current entry in `CODEOWNERS` names `@akmathur1`. Before enabling the GitHub **Require review from Code Owners** flag, staff each covered area with an eligible independent backup or a team with at least two eligible reviewers. Protect `.github/` itself. Verify that an owner's own PR can get an independent owner review. Enable the flag and change `require_code_owner_review` to `true` in the versioned policy. Until then the two-review minimum is enforceable once the baseline is active, and the team obtains area sign-offs under its working agreement. |

For an organization’s private repo, GitHub's CODEOWNERS-based automatic review requests require Team or Enterprise. While on Free, explicitly request the reviewers for each area. Once eligible, GitHub requests owners when the PR is ready for review. For any matching pattern with multiple owners, an approval from any one of them satisfies GitHub’s owner check. When two different specialties must review a high-risk change, the merge steward confirms both sign-offs. [GitHub CODEOWNERS behavior](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-code-owners)

The baseline relies on GitHub’s native PR review state. The additional **Two human sign-offs** job in #30 verifies two independent human approvals on the latest head and the `Reviewed …` / `Verified …` format. The merge steward checks those results as part of the procedure. Before making that job a required check, demonstrate that approving, dismissing, editing a review and pushing a new revision update the check GitHub actually uses for the merge candidate. A workflow that reports green on another SHA cannot satisfy that condition. Keep human accountability for secrets, consent and ledger changes even when automated reviews are green. [CODEOWNERS](../.github/CODEOWNERS) · [Required-check troubleshooting](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks)

```bash
gh api --paginate --slurp 'repos/Molterra/molterra-data-platform/rules/branches/main?per_page=100' |
  jq '[.[][] | {ruleset_id, type, parameters}]'
```

Under `required_status_checks`, compare `context` and `integration_id` with the approved list. Also check the relevant ruleset's bypass list, the PR parameters and `enforcement` using its ID. A generic `protected: true` on the branch cannot prove these specific controls. Protect CI workflow definitions with owner review. Binding the expected application identifies the check publisher. Review the workflow implementation whenever a PR changes how a required job earns a passing result.

## Prove it without writing to production

Use a private disposable repository within the entitled organization for destructive-path tests. Mirror the baseline, an equivalent uniquely named fixture check and test-role permissions. Seed the default and feature branches before installing its rules. Use only synthetic files and a disposable identity with ordinary write permission. In the real repository, prefer read-only inspection of effective rules and the merge box of a normal open PR.

1. Attempt a benign direct push to the **disposable** protected branch as the ordinary writer. Expect a GitHub rule violation. Read back its SHA and confirm it did not move. Repeat with an administrator who has no bypass entry. Exercise force-push and deletion denial on the disposable branch only. A local hook or `git push --dry-run` does not prove server-side rejection.
2. Open a fixture PR. Leave an approval missing, then make the fixture check fail. The PR must remain blocked in each state, including after all approvals arrive while CI is red.
3. Make CI pass on the current candidate, obtain two independent approvals and leave a review conversation unresolved. Confirm that the merge box blocks merge. Resolve the conversation. Add another reviewable commit and verify that stale approvals no longer count and CI runs again.
4. Advance the disposable base with another compliant PR. The original PR must satisfy the strict up-to-date check. Update the branch, get fresh approvals, and verify that only the green, reviewed candidate can squash merge. Record the successful merge SHA as the positive control.
5. For the actual `main`, save the effective ruleset ID, required contexts and app IDs, and a real PR showing the expected blocking reason before approval. Recheck when changing reviewers, workflows, permissions, entitlement or the default branch name.

## While the private repository is on Free

Keep development on feature branches and use two independent reviewers. A designated merge steward checks the latest reviewed head, current base, required CI, resolved conversations and area-owner sign-offs immediately before squash merging. After this workflow lands, `Verify main push provenance` checks each new `main` tip against its parent and the corresponding merged PR. The release coordinator holds promotion for a failed or missing check and reviews approval evidence separately. An administrator periodically reconciles branch history independently of the workflow, which a writer can change while the branch is unprotected. [Post-push audit](../.github/workflows/main-provenance.yml) Keep production credentials and real participant data out of PR jobs and defer live-data promotion until server-side controls and release evidence are verified. This interim process depends on every writer and administrator following it. Effective rules and the denial drill above are the evidence that GitHub enforces the policy.
