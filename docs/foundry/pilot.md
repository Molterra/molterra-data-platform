# Run the synthetic purchase-category pilot

The pilot answers one question. After a participant erases an accepted groceries contribution, can an old delivery make it visible to research again?

## Run locally

Install the repository dependencies with `npm ci`. Set `FOUNDRY_PILOT_DATABASE_URL` to a disposable PostgreSQL 16 database. The login must be able to run the consumer migrations, including initial creation of the consumer group roles. Run the following command from the repository root.

```sh
npm run foundry:pilot
```

Each run creates a private schema, issues a fresh synthetic offer through the consumer store, and drops that schema on exit. Only the randomized offer registered by this run can produce a pilot event. The regular participant API and workers do not publish to this stream.

| Step | Expected visible groceries records | What the runner verifies |
| --- | ---: | --- |
| Pending offer | 0 | There is no event before consent. |
| Accept groceries | 1 | Accepted v1 terms authorize this single field. The aggregate summary reports one synthetic contribution. |
| Repeat the decision and delivery | 1 | The receiver still has one record. The ledger retains one simulated reward. |
| Erase at source | 0 | The operational erasure deletes the field. The projection stores a terminal marker with the category cleared. |
| Replay the original accepted event | 0 | The marker wins. The aggregate reports insufficient data, and an individual-history request is refused before model invocation. |

The wire key is random for each offer. Two grants from the same fixture participant get different keys. A successful upsert includes the study key, terms version, recipient, purpose, retention deadline and `purchase_category`. A delete carries only the study key, record key and operation. The hosted transport also includes an attempt number so the verifier can distinguish the original deletion from a processed replay. The read-only AIP query receives the count and request kind. A count of one is meaningful here because the only possible contributor is a generated test fixture.

## Run on the development stack

Provision the development stream, keyed projection and published AIP Logic query using the [hosted setup](hosted-pilot.md). Set the server-side environment variables and mount the persistent recovery directory described there before running the same fixture against the hosted resources.

```sh
npm run foundry:pilot -- --hosted
```

The local result reports `local-postgresql` and `local-contract`. A successful hosted run reports `foundry-development` and `hosted-aip-logic` only after reading each indexed state, invoking the published query at counts one and zero, and validating both responses. An error returns a nonzero exit code. The team can attach the command output and deployment/build reference to the readiness issue.

A replay test measures visibility in the active projection. The restricted input stream still contains earlier events until the deployment's retention policy removes them. Verify hard deletion in the stream, its derivatives and backups before enrolling participants. The broader study-linked ontology and production controls have separate acceptance criteria. [Projection issue](https://github.com/Molterra/molterra-data-platform/issues/22) · [Hosted readiness issue](https://github.com/Molterra/molterra-data-platform/issues/23)
