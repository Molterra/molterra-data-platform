# Contributor offer analytics

The development dashboard answers three questions. How often does a tracked offer lead to a reward? How many decisions arrive each day? How many internal credits are granted?

| Saved chart | Calculation |
| --- | --- |
| Offer to reward credit | Of distinct tracked offers with an observed `offer_created`, how many subsequently record `reward_credited` within seven days? The default entry cohort covers the last 30 days. Recent entrants still have time to convert. |
| Daily offer decisions | Daily event totals for `offer_accepted` and `offer_declined`, shown as separate series. A decision can occur on a different day from offer creation. |
| Daily reward credits | Daily count of `reward_credited`. Each grant credits the participant's internal balance. External payout initiation and returns would need their own events. |

Each offer has a random analytics ID used across its four possible event types. Two offers from the same account have independent IDs. The denominator for the funnel is observed offers with analytics enabled. A change in consent between creation and decision can produce a missing step. Use the database for all-offer totals, sponsor costs, outstanding balances, and payout reconciliation. A declined or unanswered offer has no credit. For a decision-level approval rate, divide acceptances by acceptances plus declines for the same decision period.

Use explicit server events with person processing disabled. The publisher sends only the event name, event identity, offer-scoped analytics identity, timestamp, and fixed capture controls. Contribution fields, merchant names, health measurements, participant IDs, email, payout destinations and reward amounts belong outside the analytics payload. No mobile analytics SDK is needed for these charts. Before release, set a retention period and restrict project access to the team that operates this product. [PostHog event capture](https://posthog.com/docs/api/capture) · [Person processing](https://posthog.com/docs/data/anonymous-vs-identified-events) · [Retention](https://posthog.com/docs/privacy/data-storage)

## Provision the dashboard

The Molterra organization had one real project and a one-project allowance at setup. Creating a dedicated consumer development project requires another project slot. Once the organization has capacity, create **Molterra Consumer Development** in the Molterra US Cloud organization and use that project's own ingest token for the publisher. The operational project remains separate.

1. Set `POSTHOG_CONSUMER_PROJECT_ID` to the new numeric project ID. Supply `POSTHOG_ADMIN_API_KEY` from an operations secret store to the provisioning process. Scope this temporary key to the dedicated project with project read, dashboard write, and insight write access. The event publisher uses a separate ingestion credential.
2. Run `node packages/analytics/provision.ts` from the repository root with a Node version that executes TypeScript. The command verifies project and organization identity, creates the dashboard and three saved queries, reads the tiles back, and prints the dashboard URL. It sends no tracking events.
3. Run the provisioner once at a time. If an operation fails, rerun after resolving it. Existing tagged tiles are reused, missing tiles are created, and a conflicting untagged tile or dashboard requires inspection. Existing chart edits are preserved. [Dashboard API](https://posthog.com/docs/api/dashboards) · [Insights API](https://posthog.com/docs/api/insights) · [API scopes](https://posthog.com/docs/api/scopes)

An empty dashboard is expected before genuine, consented development traffic arrives. For release verification, compare the first observed offer and credit counts with analytics-enabled database events for the same period. The database is the source for consent receipts and money movement. [PostHog funnels](https://posthog.com/docs/product-analytics/funnels)
