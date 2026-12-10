# Running the synthetic pilot on Foundry

Use an isolated `molterra-consumer-dev` project on the Molterra tenant. The fixture sends one grant-scoped UUID and one approved `groceries` category. Provision the following resources with a development administrator, then run the verifier with a project-scoped credential. The CLI uses existing resources.

## Stream and durable delivery history

1. Create a streaming dataset dedicated to this fixture. Use the following exact stream column names and types. Configure the nullable fields to allow omission for deletes. Keep both operations on the same stream.

   | Columns | Stream type |
   | --- | --- |
   | `studyId`, `recordId`, `operation` | Required string |
   | `attempt` | Required integer |
   | `termsVersion`, `purpose`, `recipient`, `purchase_category` | Nullable string |
   | `retainUntil` | Nullable string, ISO-8601 UTC with milliseconds |

2. Connect the stream to a restricted, append-only batch input named `pilot_events`. Keep the input's retention long enough to cover a complete rehearsal and outstanding builds. Restrict the stream and its cold storage to synthetic pilot operators. Palantir documents the stream buffer and archival behavior, and the endpoint that accepts each delivery. [Streams](https://www.palantir.com/docs/foundry/data-integration/streams) · [Publish Record to Stream](https://www.palantir.com/docs/foundry/api/v2/streams-v2-resources/streams/publish-record-to-stream)

3. Persist a separately retained delivery ledger named `pilot_receipts`. In a Foundry Python Code Repository, bind the actual development input and output paths or RIDs in this transform. The output must survive raw payload retention and rebuilds of the ontology backing dataset. Restrict resetting this ledger to the project administrator. If it is unavailable or lost, suspend publishing and restore it before rebuilding the projection. [Incremental transform parameters](https://www.palantir.com/docs/foundry/api-reference/transforms-python-library/api-incremental)

   ```python
   from transforms.api import Input, Output, incremental, transform_df

   @incremental(require_incremental=True, strict_append=True, allow_retention=True)
   @transform_df(
       Output("<development receipt dataset>"),
       events=Input("<development batch events dataset>"),
   )
   def receipts(events):
       return events.select("studyId", "recordId", "attempt", "operation", "retainUntil")
   ```

4. Build a snapshot output from both datasets with the checked-in [projection SQL](synthetic-projection.sql). Bind the two datasets as SQL input aliases `pilot_events` and `pilot_receipts`. In a PySpark transform, register both dataframes under those names with `createOrReplaceTempView` and run the SQL with `spark.sql`. Configure the Spark SQL session timezone as UTC. Trigger the projection when either input changes and on a clock schedule to re-evaluate expiration even if deliveries stop. Set the build and ontology index cadence within the chosen test timeout. The query acknowledges a sequence only after every distinct integer from 1 through its maximum is present for that record. Repeated writes of one ordinal leave the count unchanged. Any delete masks the category across all subsequent builds, even after the raw delete has aged out. The earliest recorded deadline also masks a category after expiry.

5. Back one read-only ontology object type with the snapshot output. Map the names below as API property names. Set `recordId` as the string primary key. Enable exact-match search on `recordId` and `purchaseCategory`. Grant the verifier full read access to this single synthetic object type so row-level filters cannot hide an unexpected result. Keep the type restricted to operators. The AIP function described below receives a scalar count.

   | API property | Ontology type and meaning |
   | --- | --- |
   | `recordId`, `studyId` | String |
   | `lastAttempt` | Integer. Zero indicates a gap or a pending active payload. |
   | `lastDeleteAttempt` | Integer. Highest observed delete ordinal, or zero before any delete. Independent of earlier gaps. |
   | `tombstoned` | Boolean. A delete was recorded for this grant. |
   | `deleted` | Boolean. The category has been removed by tombstone or expiry. |
   | `purchaseCategory` | Nullable string. The active value can only be `groceries`. |

Both checkpoint reads query the same object index. For an upsert, the runner checks the contiguous `lastAttempt`. For a delete, the runner checks the exact `lastDeleteAttempt`, the tombstone flag and the redacted value. It then counts the search result for the same primary key and `groceries`. A positive result before erasure proves the reader can see that fixture. An empty page after the stale replay counts only once that replay's ordinal has been acknowledged. A failed request, malformed page or incomplete acknowledgement fails the test. [Search Objects](https://www.palantir.com/docs/foundry/api/ontologies-v2-resources/ontology-objects/search-objects)

## Credentials and AIP query

Use the secret store or a local environment for `FOUNDRY_PILOT_TOKEN`. Grant the development identity write access to the synthetic stream, read access to the projected object type, and execution access to the published read-only AIP Logic query. For a restricted Developer Console application allow the stream publish, object search and query execute operations, the corresponding development resources, and scopes `api:use-streams-write` and `api:use-ontologies-read`. A standalone OAuth client uses `api:streams-write` and `api:ontologies-read`. [Application restrictions](https://www.palantir.com/docs/foundry/developer-console/application-restrictions) · [Execute Query](https://www.palantir.com/docs/foundry/api/ontologies-v2-resources/queries/execute-query)

| Environment variable | Value |
| --- | --- |
| `FOUNDRY_PILOT_DATABASE_URL` | Disposable data-platform PostgreSQL 16 database for the source fixture |
| `FOUNDRY_PILOT_TOKEN` | Scoped development bearer token |
| `FOUNDRY_PILOT_STATE_DIR` | Absolute path to an existing private, persistent directory shared by the hosted runner and recovery operator |
| `FOUNDRY_PILOT_STREAM_DATASET_RID` | Development synthetic stream dataset RID |
| `FOUNDRY_PILOT_STREAM_BRANCH` | Stream branch, defaults to `master` within this dedicated dataset |
| `FOUNDRY_PILOT_ONTOLOGY` | Development ontology API name or RID |
| `FOUNDRY_PILOT_STATE_TYPE` | Mapped projection object's API name |
| `FOUNDRY_PILOT_AIP_QUERY` | Published AIP Logic function's query API name |
| `FOUNDRY_PILOT_ORIGIN` | Optional. Defaults to `https://molterra.palantirfoundry.com` |
| `FOUNDRY_PILOT_READ_TIMEOUT_MS` | Per-checkpoint readback timeout. Defaults to 120000 ms. Set it to cover stream archiving, builds and indexing, up to 3600000 ms. |

### Configure and evaluate the model

1. Create an AIP Logic function in the development project. Define `requestKind: String` and `groceriesCount: Integer` as inputs, with a `String` return value. Give it one **Use LLM** block using an approved model available on this project. Leave its tools empty. Return the block's text directly as a value.
2. In the prompt editor, insert both inputs using the variable picker where indicated below. The caller permits only `category_counts` and counts of zero or one. Use these instructions for the two supported outputs.

   ```text
   Request kind = <requestKind>
   Number of eligible synthetic groceries contributions = <groceriesCount>
   Return exactly one plain-text sentence.
   For category_counts with count 1, return exactly:
   The synthetic pilot has one approved groceries contribution.
   For category_counts with count 0, return exactly:
   There are no eligible synthetic contributions to summarize.
   ```

3. Run both counts in the Run panel. Check the exact sentences against the [synthetic AIP contract](../../packages/foundry-sync/summary.ts). In Debugger or Run History confirm the Use LLM block executed with the selected model and only those two input values. Record the development version and run references as model-execution evidence. Publish the function and set `FOUNDRY_PILOT_AIP_QUERY` to its query API name. The verifier evaluates the two responses from that endpoint. The Logic run record identifies the model that produced each one. [AIP Logic setup and Debugger](https://www.palantir.com/docs/foundry/logic/getting-started) · [Use LLM block](https://www.palantir.com/docs/foundry/logic/blocks)

## Running and recovery

Mount a persistent volume for this development stream. Use an operator-owned directory on it, with permissions `0700` and support for exclusive file creation and directory `fsync`. Set `FOUNDRY_PILOT_STATE_DIR` to its absolute path. Reuse this volume and the same stream and ontology settings across restarts, including CI runner replacement.

Run `npm run foundry:pilot -- --hosted`. Before the first publish, the runner durably creates a zero-byte file named `<recordId>.5.pending`. Its name holds the grant-scoped record key and the reserved cleanup ordinal. Each concurrent run has its own file. Normal deliveries use ordinals 1 through 4. The terminal receipt at ordinal 5 can acknowledge deletion across gaps.

A successful rehearsal removes its marker after the replay has confirmed a redacted projection and zero active matches. On failure the runner attempts terminal deletion and retires the marker on confirmation. If the process is killed or deletion cannot be verified, its marker remains on the volume. After confirming that the corresponding rehearsal has stopped, list the directory and use the record ID and ordinal from its filename to run the following command. Keep the same state directory mounted. Recovery requires only the hosted stream and ontology settings.

```sh
ls -1 "$FOUNDRY_PILOT_STATE_DIR"
npm run foundry:pilot -- --recover-delete <recordId> <cleanupAttempt>
```

The recovery command republishes that grant's terminal delete and checks the receipt and active search. It safely tolerates repeated invocations, including interruption after Foundry committed the delete. A failed confirmation leaves the marker available for a later retry.

Success verifies removal from the current indexed projection and summary. The restricted stream, its cold archives, historical transactions and backups follow separately configured retention and deletion policies. Configure and inspect their retention independently if measuring physical deletion.
