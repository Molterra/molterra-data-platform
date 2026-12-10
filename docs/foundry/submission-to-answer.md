# From a participant's submission to a stored AIP answer

A participant accepts 25 simulated cents to share one purchase category with Molterra for first-party research. A researcher later asks, **“How many accepted groceries contributions were in the pilot this week?”** That submission is one of eight eligible contributions in the weekly count. The agent receives that count and its reporting period. The stored result is an internal research answer that a human can approve.

This example uses synthetic records, the actual pilot terms and the current HTTP contract. The API and Postgres steps can run locally today. The Foundry and AIP steps describe what to build and what to expect in a development stack. Dates are UTC. [Pilot terms](../../packages/contracts/demo.ts) · [Consumer API](../consumer-api.md) · [Build and verification runbook](pilot-runbook.md)

```mermaid
flowchart LR
    subgraph Consumer["Consumer service and Postgres"]
        direction TB
        A["Participant accepts<br/>groceries"] --> B["Commit decision, category<br/>and simulated credit"]
        B --> C["Return accepted offer<br/>to participant"]
    end
    subgraph Ingestion["Proposed Foundry ingestion"]
        direction TB
        D["Worker rechecks grant<br/>and publishes accepted field"] --> E["Pipeline applies deletions<br/>and builds current rows"]
        E --> F["Ontology indexes ConsentGrant<br/>and Contribution"]
    end
    subgraph Research["Proposed weekly research workflow"]
        direction TB
        G["Close week and reconcile<br/>indexed evidence"] --> H{"Meets release policy?"}
        H -->|Yes| I["Agent drafts answer from<br/>count, unit and dates"]
        H -->|No| J["Withhold count"]
        I --> K["Validate and store<br/>ResearchAnswer"]
        K --> L["Approve for<br/>internal readback"]
    end
    Consumer -->|Outbox| Ingestion
    Ingestion -->|Objects| Research
```

## 1. The participant decides

A source adapter filters an eligible event for a linked shopper. The offer service uses an opaque reference to issue an expiring quote. The participant can open the inbox even with push disabled. The Foundry projection excludes Square references and the offer-scoped analytics ID. Optional analytics follows its own delivery path. The research workflow starts from an accepted decision. A person who declines can still use the inbox. [Source intake and refunds](../square-intake.md) · [Analytics contract](../analytics.md)

| Displayed term | Synthetic offer |
| --- | --- |
| Field and proposed submission | `purchase_category` = `groceries` |
| Recipient and purpose | `Molterra` · `First-party purchase category research` |
| Retention and terms version | 30 days from acceptance · `purchase-category-v1` |
| Decision deadline | 2026-12-03 11:00 UTC |
| Reward | USD 0.25, simulated |

At 12:00 UTC on December 2, before the offer expires, the authenticated participant submits the following request. The consumer session binds it to the owner of the offer. The client does not supply its own reward, retention duration or grant ID.

```http
POST /v1/offers/00000000-0000-4000-8000-000000000001/decision
Authorization: Bearer <consumer-session>
Content-Type: application/json

{"decision":"accept","category":"groceries"}
```

The API returns the offer with status `accepted`. In a fresh synthetic account, `GET /v1/credits` now shows `balanceCents: 25` and `simulated: true`. Repeating the same request leaves one credit. The server test exercises this through concurrent HTTP requests against Postgres. [Participant route tests](../../apps/api/server.test.ts) · [Decision transaction](../../packages/db/index.ts)

## 2. The accepted row becomes a Foundry object

| Checkpoint | What an authorized operator should find for this submission |
| --- | --- |
| Postgres commit | One `offer_decisions` row keyed by the offer ID, one `contributions` row with `category = groceries` and `delete_after = 2027-01-01T12:00:00Z`, and one `reward_transfers` row. |
| Proposed sync | A durable outbox reference to this acceptance. The worker joins against the issued terms and still-retained field just before publishing. Replaying this reference preserves the logical event key. |
| Foundry stream | The allowlisted event contains `purchase_category` and its grant metadata. A stream receipt acknowledges ingestion. The pipeline still has to apply tombstones, validate the grant and publish its current-state datasets. |
| Ontology index | One `ConsentGrant` keyed by `00000000-0000-4000-8000-000000000001`, and one `Contribution` keyed by `00000000-0000-4000-8000-000000000001/purchase_category`. Following the contribution's grant link yields the accepted recipient, purpose and deadline. |

The database schema uses the accepted offer ID as the decision key. The proposed mapping uses that ID for the grant and adds the field name for the contribution. That lets a retry update the same logical objects. The December 3 deadline limits when a participant can accept. The January 1 deadline limits how long Molterra can use the accepted field. [Storage schema](../../packages/db/migrations.ts) · [Wire example and pipeline rules](data-flow.md) · [Object and link definitions](ontology.md)

## 3. One submission joins a research week

The template fixes the category, terms, recipient, purpose and week. In this run “this week” means **November 30, 00:00 UTC through December 7, 00:00 UTC, end exclusive**. Use the grant decision time. A late stream delivery for a December 6 decision belongs to this week. The workflow waits until the source, canonical datasets, indexes and deletion stream are reconciled through the chosen snapshot. If completeness cannot be established, the question waits. An accepted object becoming visible does not itself invoke a model.

| Private synthetic inputs | Effect on this question |
| --- | --- |
| Participant A submits two distinct accepted groceries offers, including the December 2 offer above | 2 contributions |
| Participant B submits two, and C, D, E and F submit one each | 6 more contributions |
| F also submits one accepted `dining` offer on December 6 | Outside the fixed category |
| C submits a groceries offer at 00:00 UTC on December 7 | Belongs to the next week |
| A retries the original decision or the publisher resends the original event | Same offer and field key, counted once |

Inside the restricted calculation, that yields **8 eligible contributions from 6 distinct participants**. The proposed rehearsal threshold is 5 distinct eligible participants in that category. The privacy owner must approve the actual release policy, including limits on overlapping questions and successive releases. Six is an internal check. Only the contribution count, unit and dates reach the model. Neither the count nor the credit supports a claim about total purchases, dollars spent, or all pilot participants.

## 4. The agent gets a question with bounded evidence

The scheduled workflow records the `ResearchQuestion` with key `weekly-groceries-v1/2026-11-30`. It binds the approved question template to a complete aggregate. The agent's fixed instruction supplies the question wording. The only variable research data it receives is the released result.

```json
{
  "count": 8,
  "unit": "accepted groceries contributions",
  "weekStart": "2026-11-30T00:00:00Z",
  "weekEndExclusive": "2026-12-07T00:00:00Z"
}
```

The agent drafts a sentence using this input. The writer checks the structured fields and permitted wording against the certified evidence. “Eight people purchased groceries” fails even though the number is correct. “Eight of ten submissions were groceries” fails because the input has no denominator. An incomplete week or suppressed group never reaches the agent. [Agent input, output and validation contract](aip.md)

## 5. The answer becomes a durable, reviewable object

The writer applies `storeResearchAnswer` and creates a draft with answer ID `answer/weekly-groceries-v1/2026-11-30/snapshot-01`. Replaying the same completed run resolves to that object. It links to the question, identifies the evidence revision, and stores the verified count, unit, reporting dates, bounded summary, status and earliest contributing deadline. In this fixture the earliest deadline is January 1 at 12:00 UTC. The private evidence records which grants contributed so governance can find every affected answer.

A reviewer checks the unit, week, current evidence and permitted use before applying `approveResearchAnswer`. An authorized internal reader can then retrieve the approved result by its question. For the sample revision, the internal read surface could return the following projection.

```json
{
  "questionId": "weekly-groceries-v1/2026-11-30",
  "status": "approved",
  "count": 8,
  "unit": "accepted groceries contributions",
  "weekStart": "2026-11-30T00:00:00Z",
  "weekEndExclusive": "2026-12-07T00:00:00Z",
  "summary": "The pilot recorded 8 accepted groceries contributions for the UTC week starting 2026-11-30."
}
```

The session transcript has a separate lifecycle. The participant's result remains their accepted offer and simulated credit in the consumer API. [Writeback and readback](aip.md) · [Reader and writer permissions](access.md)

## 6. What happens if A erases their account?

Suppose the eight-count answer has already been approved. A's erasure removes two matching contributions. Once the deletion is known, block reads of the affected answer, invalidate its evidence and evict any cached projection. During a sync gap, hold reads if current eligibility cannot be established. The rebuilt calculation has six contributions from five people. Publishing that new number beside a previously disclosed eight could reveal A's two contributions, even though both cohorts pass the example threshold. Hold any corrected release for privacy review. Remove the invalid body and its copies under the deletion procedure. A reviewer can verify progress using opaque job references and completion times. [Tombstone and retention handling](data-flow.md) · [Deletion rehearsal](pilot-runbook.md)

If E and F had erased **before** the first release, the six remaining contributions would come from four people. The workflow would withhold the count and skip the agent entirely. When the earliest deadline arrives, invalidate the dependent answer even if no account-erasure request occurred.

## Reproduce the arithmetic locally

Run this from the repo root with a disposable PostgreSQL 16 connection. The SQL reads inline synthetic rows, writes nothing, and uses a fixed as-of time for each case. It assumes the input to the calculation has already passed the grant, terms and canonicalization checks in the sync design.

```sh
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -f docs/foundry/examples/weekly-groceries.sql
```

Expect `8` for the complete week and SQL `NULL` for each of the other three cases. A null in this local diagnostic means the workflow has no count it may pass to the model. The example covers a small group, an incomplete index and a previously released answer that was invalidated. The [development runbook](pilot-runbook.md) adds the actual stream, object, agent, Action and deletion checks that need a stack.
