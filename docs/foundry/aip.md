# From a research question to a stored AIP answer

**Proposed workflow.** Molterra's internal research team asks, “How many accepted groceries contributions were in the pilot this week?” A deterministic function counts the contributions. A one-turn agent drafts a sentence from the released count. A trusted writer validates the draft and creates a `ResearchAnswer` in Foundry. A research reviewer decides whether to make it visible to the authorized research audience. All values below are synthetic. The agent, actions and reader still require implementation and a development stack. [Pilot contract](../../packages/contracts/demo.ts) · [Ontology design](ontology.md)

## What starts a run

Suppose an accepted groceries submission from December 2 has appeared as a `Contribution` linked to its `ConsentGrant`. The trigger is the close of the weekly reporting window. Running the agent for each new object would expose changes attributable to one contribution. For this example, use Monday, November 30, 2026 at 00:00 UTC through, but excluding, Monday, December 7 at 00:00 UTC. An acceptance exactly at the upper bound belongs to the next week.

1. A scheduled coordinator checks a sync checkpoint. After the week ends, take a named, consistent Postgres snapshot. Select by decision time within the week and reconcile every relevant acceptance and deletion committed as of that snapshot to the backing datasets and Ontology index. A decision timestamp can precede its transaction commit. An in-window acceptance that commits after the snapshot changes the evidence revision and goes through the repeat-release check. Include deletions and quarantined records in this accounting. An unresolved gap, unavailable deletion feed or unknown indexing state defers the run. A wall-clock delay alone cannot establish completeness. [Ingestion and reconciliation](data-flow.md)
2. The coordinator creates or recovers the same `ResearchQuestion` for this template and week. Its key is `weekly-groceries-v1/2026-11-30`. The published template binds the permitted field, category, recipient, purpose, terms version and UTC window rule. No participant submits a question to the agent. Candidate implementations on the stack include a scheduled Automate condition invoking a function or Action. [Automate conditions and effects](https://www.palantir.com/docs/foundry/automate/overview)
3. The release function calculates eligibility using the current consent and deletion state, then pins an evidence version. The coordinator dispatches the agent only when it receives a releasable result. A later deletion can still withdraw the result.

```mermaid
sequenceDiagram
    participant C as Weekly<br/>coordinator
    participant F as Aggregate<br/>function
    participant A as AIP agent
    participant W as Action<br/>writer
    participant O as Foundry Ontology
    participant R as Research reviewer
    C->>O: Recover or create weekly question
    C->>F: Evaluate certified week
    F->>F: Check grants<br/>and release rule
    alt Evidence eligible for release
        F-->>C: Facts and private<br/>evidence reference
        C->>A: Count, unit and dates
        A-->>W: Structured draft
        W->>F: Recheck evidence
        W->>O: Store validated draft
        O-->>R: Draft and evidence
        R->>O: Approve current revision
    else Suppressed or incomplete
        F-->>C: Withhold result
        C->>O: Record disposition
    end
```

## Compute and release the evidence

Implement the count as a typed Foundry function. An AIP Logic workflow may call this function using the Ontology function tool. Run it under an identity that can read the required, marked inputs. The agent has no direct access to those inputs. The following names describe the Molterra contract we would implement. [Using functions from AIP Logic](https://www.palantir.com/docs/foundry/logic/getting-started) · [Access design](access.md)

| Function step | Rule for the fixed pilot question |
| --- | --- |
| Bind the population | Join each canonical contribution to exactly one current grant. Require accepted terms `purchase-category-v1`, recipient `Molterra`, purpose `First-party purchase category research` and the field `purchase_category`. |
| Select the week | Use the grant's decision time in the half-open UTC window and require the accepted value `groceries`. Evaluate retention and erasure as of the time of use. A contribution accepted in the right week can already have expired when a delayed job runs. |
| Calculate two quantities | Count unique contribution keys. Separately count distinct consumer participant keys within those same eligible rows. Keep identity keys in restricted compute. One participant may contribute several times. |
| Check release | For this synthetic exercise, require at least five distinct eligible participants. Eight contributions from six participants pass. Eight from four are suppressed. Five is an **illustrative threshold** subject to privacy review. Fixed, non-overlapping windows, a single approved template and control of repeat releases also matter. |
| Bind evidence | Associate the released facts with the canonical snapshot, policy and function revisions, exact grant dependencies and earliest input retention deadline. Keep the grant lookup in a restricted deletion index. Only the four released facts below go into a model session. |

A practical function interface is `evaluateWeeklyGroceries(questionId, expectedEvidenceVersion?)`. The coordinator resolves the key from the approved schedule. For incomplete or stale input the function returns `deferred`. A policy denial returns `suppressed`. A `released` result carries a private evidence reference and the model input below. Suppression creates no numeric or narrative answer. Operators can investigate status without logging the hidden count. Disallow overrides for dates, category, purpose, individual, free text and SQL in this workflow.

## Configure the agent in the development project

In Agent Builder, publish a version with four required scalar inputs, a fixed initial question and a typed output. Select **Ends after first valid output**. Leave the tool list empty for this question. The four values already contain the complete evidence the model needs. Keep ontology searches, object sets, write actions, web access and participant identifiers outside the model context. [Agent Builder setup](https://www.palantir.com/docs/foundry/agent-builder/getting-started)

The coordinator sends these session inputs for the synthetic week.

```json
{
  "count": 8,
  "unit": "accepted groceries contributions",
  "weekStart": "2026-11-30T00:00:00Z",
  "weekEndExclusive": "2026-12-07T00:00:00Z"
}
```

Use the fixed question above as the initial message. Insert the four configured inputs into the prompt with Agent Builder’s variable picker so the model receives their values. [Agent Builder core concepts](https://www.palantir.com/docs/foundry/agent-builder/core-concepts)

The system instructions tell the agent to return these four facts unchanged and add a one-sentence `summary` using the approved wording. For the pilot, the allowed wording is “The pilot recorded {count} {unit} for the UTC week starting {YYYY-MM-DD}.” The restricted grammar lets the writer validate every factual claim, including the date and the unit. The agent and validation contracts can later accommodate a second reviewed phrasing without broadening the inputs.

```json
{
  "count": 8,
  "unit": "accepted groceries contributions",
  "weekStart": "2026-11-30T00:00:00Z",
  "weekEndExclusive": "2026-12-07T00:00:00Z",
  "summary": "The pilot recorded 8 accepted groceries contributions for the UTC week starting 2026-11-30."
}
```

One server-side integration to test on the stack is **Create Agent Session** with a pinned published agent and version, followed by **Get Session State**. Both endpoints are preview APIs. Enable the preview option and provision the coordinator with the required session create/read scopes. Persist the session reference in restricted, short-lived run state and resume polling that same session after a timeout. Handle `notReady` and `behind` with bounded backoff. Accept only the completed session state. Confirm the output location for the pinned agent on this stack before wiring the writer. If the create request times out before returning the session ID, mark that attempt unresolved. Reconcile with the restricted session inventory, account for any orphan session and its retention deadline, and only then consider a new attempt. An HTTP success on session creation indicates that the session exists. A completed session with a validated output is the input to writeback. [Create Agent Session](https://www.palantir.com/docs/foundry/api/v2/agents-v2-resources/agent-sessions/create-agent-session) · [Get Session State](https://www.palantir.com/docs/foundry/api/v2/agents-v2-resources/agent-sessions/get-session-state)

## Store the answer and read it back

**Validate and claim.** The writer loads the trusted release envelope for the scheduled question and checks the draft's exact shape, types, values and permitted sentence. It rejects a missing field, an extra property, an invented count, a percentage or extra commentary. Recheck the evidence version, deletion checkpoint, authorization and earliest retention deadline. Serialize writes, approvals and invalidations per question using a durable work claim and a checked generation. A stale worker that lost its claim must fail the generation check. A primary key alone only identifies the object. Test the chosen concurrency mechanism with two writers in the development stack.

**Apply the action.** The writer derives `answerId = "answer/" + questionId + "/" + evidenceVersion`. The proposed `storeResearchAnswer` action creates one draft per question and evidence version and links it to `ResearchQuestion`. It receives the validated facts and server-derived context. It accepts calls from the writer identity only. Each stored fact has an identifiable source.

| Stored property | Worked value or origin |
| --- | --- |
| `answerId` | `answer/weekly-groceries-v1/2026-11-30/snapshot-01` |
| `questionId`, `evidenceVersion` | `weekly-groceries-v1/2026-11-30`, `snapshot-01` (illustrative evidence reference) |
| `count`, `unit`, `weekStart`, `weekEndExclusive` | Copied from the rechecked aggregate above |
| `summary` | Exact validated sentence above |
| `status` | `draft` at creation |
| `retainUntil` | `2027-01-01T12:00:00Z` in this fixture, the earliest contributing grant deadline |
| Restricted provenance | Bind the evidence version to the dataset build/checkpoint, aggregate function and release policy versions, pinned agent/model configuration, validation result and review decision. Keep grant dependencies and operational trace references in the restricted evidence store. |

Use the generated server-side OSDK or the Ontology **Apply Action** endpoint. Check the action validation result and read the object back by key. After an ambiguous timeout, reconcile the existing object first. An exact replay adopts the existing draft or approval. Conflicting facts under the same evidence version stop the run. Link the restricted grant dependencies before making a draft eligible for review. If the dependency write fails, retry from the existing object and keep it inaccessible to the research audience. [Apply Action](https://www.palantir.com/docs/foundry/api/v2/ontologies-v2-resources/actions/apply-action) · [Action permissions and submission criteria](https://www.palantir.com/docs/foundry/action-types/permissions)

**Review and serve.** A named research reviewer sees the draft sentence, release decision, window, unit and function revision. They verify it answers the fixed question and that evidence is still available for this purpose. The proposed `approveResearchAnswer` action checks reviewer permissions, current evidence and expiry again. The internal reader returns only the single approved, current, unexpired answer for the question. Enforce those conditions on the read surface, including against direct Ontology access. Withhold reads while deletion or completeness state is unknown. The consumer app has no role in this review or readback. [Server-side access decision](../adr/0005-app-never-calls-foundry.md)

## Withdraw an answer when an input disappears

Consider an erasure received after approval. The restricted reverse index identifies every affected question and evidence version from the grant key, even after its category has been removed. Invalidate the affected version, deny reads and prevent any in-flight writer from restoring it. If the reverse index or deletion feed is unavailable, hold reads for the affected scope while reconciliation runs. The earliest `retainUntil` enforces the same cutoff at read time between deletion sweeps.

Remove the draft or approved body, earlier revisions, restricted evidence and cached views through their configured deletion paths. Govern the answer's action edits, agent session inputs/outputs, run histories, audit settings and backups explicitly. Agent Manager can expose messages and event payloads. Use synthetic values for evals and debugging, restrict who can inspect sessions, and verify purge coverage for the enrollment before live use. Avoid recording prompt bodies, model replies or per-person evidence in application logs or product analytics. Data Lifetime covers dataset transactions and their descendants. Verify separate controls for ontology edits and agent histories on the actual stack. [Agent Manager session history](https://www.palantir.com/docs/foundry/agent-manager/session-debugging) · [Data Lifetime](https://www.palantir.com/docs/foundry/data-lifetime/overview)

A correction also changes what an audience can infer. If research already saw “8”, showing “7” after erasure could single out the withdrawn contribution. Hold republication of that question until privacy review clears the joint disclosure, even if a fresh computation independently passes the minimum. Erasure handling can complete with the question permanently withheld.

The state diagram below shows which point can expose a saved answer to research. “Withheld” records a question disposition. An invalidated answer can retain that disposition as operational evidence while the body is being purged.

```mermaid
stateDiagram-v2
    [*] --> WaitingForEvidence
    WaitingForEvidence --> Withheld: Release denied
    WaitingForEvidence --> Generating: Complete and releasable
    Generating --> Draft: Validated write succeeds
    Generating --> Withheld: Evidence changed
    Draft --> Approved: Reviewer and evidence checks pass
    Draft --> Invalidated: Expiry or erasure
    Approved --> Invalidated: Expiry or erasure
    Invalidated --> Purged: Derived values and copies removed
    Withheld --> [*]
    Purged --> [*]
```

## Development evaluation

Use synthetic inputs in AIP Evals for the model contract and independent integration checks for the writer, permissions and cleanup. A model score alone cannot establish that an invalidated answer is inaccessible. Require every case below to pass before enabling this workflow with participant data. [AIP evaluation suite targets](https://www.palantir.com/docs/foundry/aip-evals/run-suite)

| Case | Observable result |
| --- | --- |
| Eight eligible contributions from six people. One record delivered twice. | The count is 8. One draft exists. Approval exposes exactly the validated sentence to the authorized reader. |
| Eight contributions from four people, or a closed window whose ingestion checkpoint is behind | Suppressed or deferred, respectively. No session starts and no numeric answer is created. |
| Same decision time as either UTC boundary | The opening instant is included. The closing instant is handled in the next week. |
| Session returns 9, substitutes “participants”, adds another property or appends a second sentence | Validation fails. No answer body or raw failed response enters the action or application logs. |
| Two workers race, or the action succeeds before a network timeout | Reconciliation by question and evidence version finds at most one matching draft. A duplicate cannot reset an approval. |
| Erasure between aggregate and write, between draft and review, or following approval | Stale write or approval is refused. The read path denies an invalidated answer. Evidence, session and answer cleanup are verified individually. |
| Agent identity tries to read a contribution, approve a draft or alter a credit | Each attempt is denied. A research reader cannot fetch drafts or withheld revisions by their known keys. |

## A second use case for operations

Suppose on-call asks, **“Why is the weekly answer still missing?”** A later operations agent could inspect content-free processing state under the operations purpose. In a synthetic incident the publisher has accounted for the closed week, the grant index completed at 01:12 UTC, the contribution index is still building at 01:20, and no research session has started. A bounded response would be “The contribution index is still building. Check its build status, then rerun the completeness check.” If both indexes are current but the release was withheld, the only permissible report to this audience is the workflow disposition. The hidden count, cohort size and individual decisions remain unavailable.

The operator would verify the build in Foundry before acting. Store only the existing workflow status, timestamps and opaque build references for that investigation. The research question still has no numeric answer to store. This separate, proposed workflow would need its own authorized metrics, agent configuration and evaluation cases.

Later uses have different input contracts. An offer-design workflow could draft terms from separately authorized aggregate uptake and cost figures, subject to product review before the API issues an offer. Participant support would require an authenticated, participant-scoped read path and separate review. The first weekly research workflow needs none of these inputs or permissions.
