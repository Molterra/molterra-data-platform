# Privacy and security register

Last reviewed November 30, 2026. The current iPhone prototype offers a simulated USD 0.25 credit for one synthetic purchase category for Molterra’s own research. The quoted 30-day retention period applies to the accepted category. Consent receipts, account identifiers, analytics records and ledger entries need their own retention decisions. [Offer terms](../packages/contracts/demo.ts) · [Database schema](../packages/db/migrations.ts)

Update the relevant row when a source, field, recipient, purpose, reward, vendor or retention period changes. Keep its ID stable so issues and pull requests can reference it. The owner roles below are proposed. When work starts, add the responsible person and issue link. When it closes, record the date, scope and a test, drill or reviewed decision. Use synthetic examples and redacted evidence links here. Keep credentials, participant records and confidential agreements in their respective restricted systems.

## Source and use limitations

| Source or use | Current decision | What would justify revisiting it |
| --- | --- | --- |
| Participating merchant | Candidate for the first live pilot. A receipt-ready reference linked to an enrolled shopper is sensitive even before a category is shared. | A merchant agreement for the exact use, enrollment and disconnect flows, and a preview that lets the participant see the category before Molterra receives it. See OPEN-01. [Merchant pilot design](ios-sources.md#from-prototype-to-a-merchant-pilot) |
| iPhone notifications, Wallet and bank feeds | A phone-only app cannot read the general notification feed. A selected Wallet card tap does not establish item or purchase completion. FinanceKit requires an entitlement and eligible accounts. Bank-feed updates may arrive after checkout. | Evaluate a documented source for its actual coverage, permitted use and latency. The planned phone prompt comes from Molterra after a merchant signal. [Source decisions and Apple references](ios-sources.md#source-decisions) |
| WHOOP and HealthKit | Exclude both from the paid data catalog. WHOOP’s standard API terms prohibit third-party sale or licensing even with member consent. Apple prohibits selling HealthKit information to brokers or resellers. | Reassess a specific use only against its applicable provider terms and Apple rules. [WHOOP API terms](https://developer.whoop.com/api-terms-of-use/) · [HealthKit privacy](https://developer.apple.com/documentation/healthkit/protecting-user-privacy) |
| External buyers | The pilot quote names Molterra as recipient. It grants no buyer access. | Review the named buyer, fields, purpose, source rights, Apple rules and deletion obligations before offering that transfer. See OPEN-08. [Apple data-use rules](https://developer.apple.com/app-store/review/guidelines/#data-use-and-sharing) |

## Tested in the prototype

**Account setup (`account-v1`, synthetic testing only):** On explicit save, Molterra stores legal name, birth date, state, ZIP and current area, reward, precise-location and analytics choices with the server timestamp in PostgreSQL for eligibility and restoring setup. Kept until account erasure; later choice saves replace the prior snapshot. No reward, no research use, no Foundry export. The service role reads the profile; reporting and the sync worker have no grant. Deleting the identity cascades to the setup row. This is not an audit history of research grants. Counsel review, retention for abandoned accounts, provider revocation, identity verification and backup deletion are release gates. [Contract](consumer-api.md#saving-account-setup)

| Control | Evidence and scope |
| --- | --- |
| A participant decides on the exact offer shown. | The API resolves the participant from a consumer session issued after Core verifies the sign-in. Another participant's offer reads as not found. The store scopes decisions to the participant, rejects expired offers and records a decline without a category or credit. [API tests](../apps/api/server.test.ts) · [Store tests](../packages/db/store.test.ts) |
| Square intake stores no purchase payload. | Signed fixtures verify signature rejection, the completed-purchase filter, unlinked and disconnected shoppers, duplicate deliveries and updates, refunds before and after a decision, and a refund racing an acceptance. A full-table scan finds no Square ID, amount, receipt or merchant detail. Live sandbox delivery and enrollment remain in OPEN-01. [Intake design](square-intake.md) · [Intake tests](../apps/api/sources.test.ts) |
| Apple, Google and email sign-in store no raw provider ID or address. | The API verifies a signed token or emailed code and keeps a pseudonymous keyed digest. Resend receives the address and code for delivery; vendor retention must be reviewed before launch. Tests cover invalid tokens, code lockout and expiry, isolation and deletion against stand-ins only. Per-client rate limiting is not built. [ADR 0007](adr/0007-consumer-sign-in.md) · [Sign-in tests](../apps/api/sign-in.test.ts) · [Role test](../packages/db/governance.test.ts) |
| An accepted contribution earns one internal credit. | The decision, category and transfer commit together. Concurrent retries produce one transfer, and a failed credit rolls back the acceptance. [HTTP-to-PostgreSQL test](../apps/api/server.test.ts) · [Rollback and concurrency tests](../packages/db/store.test.ts) |
| Expired category values are deleted on a schedule, and overdue rows alert. | The sweep removes due fields, preserves the credit and records each run. It fails if a field is over two hours past due, was deleted late, or no sweep ran in two hours. Replaying an approval after purge cannot restore the field. The hourly workflow is off until the hosted database exists. [Sweep and alert test](../packages/db/governance.test.ts) · [Retention test](../packages/db/store.test.ts) · [Schedule](../.github/workflows/retention.yml) |
| A participant's whole account can be erased. | Erasure deletes categories, analytics rows and unpaid offers and decisions. It replaces merchant and analytics links on paid offers and blocks new intake for the ID. The ledger is unchanged. It deletes the Core sign-in link, sessions, Square links and purchase digests, so a later sign-in starts a new account and later Square purchases are ignored as unlinked. It does not reach backups or PostHog. [Erasure test](../packages/db/governance.test.ts) · [What erasure keeps](#what-erasure-keeps) |
| Database access is least-privilege. | Separate group roles for the service, the deletion jobs and reporting. Migrations run as a non-superuser schema owner. Tests drive the full offer journey as the service role and verify each denied read and write. A test fails on any table without a declared grant and erasure decision. [Role tests](../packages/db/governance.test.ts) · [Role setup](development.md#database-roles) |
| Reads of contributed categories are logged. | Reporting reads categories only through a function that appends login, role, purpose, participant filter and row count, never the value, to an append-only table and the server log. The service role cannot read categories. [Access log test](../packages/db/governance.test.ts) |
| Analytics is optional and off by default. | Revocation removes unsent events. The publisher uses an offer-scoped ID and an allowlist that excludes the category, participant ID and reward amount. Previously sent events have a separate lifecycle in OPEN-04. [Dispatcher tests](../packages/analytics/dispatch.test.ts) · [Payload test](../packages/analytics/transport.test.ts) |

### What erasure keeps

These rows survive `erase_participant`. They carry no category, merchant reference or analytics link. Finance and privacy counsel set their retention period under OPEN-07. Until then they are kept.

| Kept | Why |
| --- | --- |
| `participants` row: ID, analytics off | The ledger's credit account. The erasure record references it. |
| Paid `offers`: terms, amount, currency, times. New random merchant and analytics IDs | Shows what each credit was for and the terms the participant accepted |
| `accept` decisions on paid offers | Each transfer's foreign key requires the decision behind it |
| `reward_transfers` | Balanced ledger entries. Needed for payout reconciliation and accounting |
| `participant_erasures` | Proves when erasure happened and blocks re-intake for the ID |
| `contribution_access_log` rows naming the participant | Security record of who read their data. No values |

Outside this database, erasure does not reach backups (OPEN-03 restore drill), PostHog events already sent (the command lists every original analytics ID; OPEN-04), or Molterra Core's own account.

## Open work

| ID and milestone | Proposed owner | Evidence needed to close |
| --- | --- | --- |
| OPEN-01 · First merchant event | Partnerships + backend | Record rights for the exact fields and purpose. Test source-link opt-in, signed events, duplicate and canceled purchases, disconnect and an unregistered shopper. Set an expiry for references on unanswered offers. Inspect a synthetic trace to verify the pre-approval payload. |
| OPEN-02 · Network-accessible pilot | Backend + security | Inbox reads, decisions and credits are bound to the Core-verified participant, with cross-account denial tested ([Consumer API](consumer-api.md)). Still open: TLS termination and deployment, rate limiting on `POST /v1/session`, creating the hosted per-role logins ([Role setup](development.md#database-roles)), and verifying operator access, encryption in transit and at rest, secret rotation and access-log retention. |
| OPEN-03 · First real participant | Research operations + backend | The sweep, overdue alert and erasure are tested. Remaining: enable the hourly workflow against the hosted database and route its failure alert to a named responder. Verify the identity behind an access or deletion request. Run a restore drill that reapplies erasures to restored backups. Set how long the retained ledger rows, erasure records and access log are kept. [Operations plan](development.md#operations-before-live-use) |
| OPEN-04 · Hosted database and analytics | Platform + product operations | Verify the dedicated Neon development database after provisioning. When a PostHog project slot opens, verify project access, payloads, retention and deletion for sent events. Set a cleanup period for delivered outbox rows. [Hosted setup](development.md#hosted-development-database) · [Analytics setup](analytics.md#provision-the-dashboard) |
| OPEN-05 · Physical-device pilot | Mobile + product | Verify generic lock-screen copy, token removal on disconnect, stale offers and inbox access with notifications denied. Demonstrate equal reward eligibility with push and optional analytics disabled. [Phone pilot plan](ios-sources.md#from-prototype-to-a-merchant-pilot) |
| OPEN-06 · Live incident readiness | Security + operations | Name the responder. Run a tabletop exercise for a compromised merchant credential or purchase information appearing in logs. Record how to stop intake, revoke access, establish scope, and decide who must be notified. |
| OPEN-07 · First real reward | Finance + privacy counsel | Review the pilot jurisdiction, distribution channel, incentive terms, valuation, enrollment and withdrawal. For a California launch, assess whether financial-incentive notice rules apply. Test funding limits, duplicate callbacks, payout reconciliation and returns before moving money. Keep credits simulated for TestFlight testing. [California incentive notices, §7016](https://privacy.ca.gov/wp-content/uploads/sites/357/2026/03/ccpa_regulations_eff_20260101-1.pdf#page=33) · [Payout design](architecture.md#the-transaction) |
| OPEN-08 · First buyer delivery | Product + privacy counsel | Document rights for the named recipient and purpose, including any applicable sale, sharing or data-broker obligations. Demonstrate a buyer-specific offer, a delivery authorized by its receipt, and how withdrawal and deletion reach the recipient. |

## Vendor options

Both options are under evaluation. Product and security own the proposed evaluation. Per-offer receipts and credits belong in Molterra’s database. A vendor workspace can reference this register and hold evidence of how those controls operate.

| Option | Role to evaluate | Decision still open |
| --- | --- | --- |
| Vanta | Workspace for a processing inventory, privacy impact assessments, risks, controls and evidence. Privacy Management requires a current plan with a privacy framework enabled. | Request an itemized quote covering the framework, implementation and ongoing access. Demonstrate an export and a link from a processing activity to a redacted CI result. [Product documentation](https://help.vanta.com/en/articles/13121638-privacy-management-product-overview) · [Pricing](https://www.vanta.com/pricing) |
| Rhymetec | Hands-on security and privacy support, potentially operating the Vanta workspace. | Request a scoped proposal naming who maintains the register, their access, review cadence, incident responsibilities, deliverables and handoff to Molterra. [Services](https://rhymetec.com/) · [Vanta implementation example](https://www.vanta.com/customers/registrar-corp) |

Use one synthetic offer to evaluate both options. Ask the team to trace merchant enrollment, the 25-cent quote, approval, credit and deletion. They should be able to identify the owner, show evidence for the tested steps and point to the open items above.
