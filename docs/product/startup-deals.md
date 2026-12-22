# YC deals for the consumer data product

Reviewed December 10, 2026 for Molterra’s Winter 2027 batch. Start with offers that cover work already planned: development tools, a dedicated Postgres database, consented analytics, and recruiting one merchant for the purchase-category study. Each vendor link below opens the offer in [YC Bookface](https://bookface.ycombinator.com/deals). The credit amounts are provider limits. Actual savings depend on approved coverage, existing grants and what we would otherwise pay.

## Redemption status · December 10, 2026

Molterra already uses Devin. Bookface recorded redemptions for the other **29** listings. The table tracks what happened with the vendors after that step. An issued coupon, an application and a credit posted to a billing account are different outcomes.

| Vendor | Provider status | Next action |
| --- | --- | --- |
| Slack | Business+ upgrade confirmed. One seat, $1.58 due at checkout. | Budget $13.50/month beginning December 20 during the 12-month discount. |
| Linear | Created the US [Molterra workspace](https://linear.app/molterra). Business activation awaits billing approval. | Checkout shows $0 now and $18/month for the current seat after 12 months, plus applicable tax. Obtain approval for the renewal before subscribing. |
| Granola | Checkout succeeded at $0 for two Business seats. | Review before the 100% discount expires in 12 months. The current two-seat renewal is $28/month before tax. |
| Cal.com, Common Paper | Both providers issued coupons. | Apply to the intended company plan after reviewing seats and renewal. |
| Loops | Coupon available. Loops requires 1,000 contacts before activation. | Apply once an eligible company account reaches that threshold. |
| Stripe | Bookface sent the redemption to Stripe. Stripe says activation instructions follow within one business day. | Check the company dashboard once instructions arrive. Confirm fee coverage before activating the credit period. |
| Apollo | Support confirmed the existing free account and said to request the promotion at purchase because it expires once issued. | Contact support when an annual plan is approved. |
| Openmart | Its sales team received the YC pricing request and founder profile. | Verify the quoted rate before purchase. |
| Palantir, Drata | Requests delivered to the vendors about applying YC terms to existing agreements. | Confirm the incremental benefit, applicable term and renewal. |
| Vanta, Rhymetec | Both received requests for the YC pricing and scope. | Compare itemized proposals with the existing compliance agreement. |
| Pylon | Introductory demo booked for December 15, 9:00–9:30 a.m. Pacific. | Use the demo to verify plan and discount. |
| Notion | The provider said the trial is unavailable for the signed-in account. | Existing-account eligibility remains unresolved. |
| OpenAI, Anthropic | Existing company credit history verified. W27 applications are in progress. | Confirm the requested spend estimates and submit. The signed-in individual Claude plan is ineligible for the separate Team usage offer. |
| AWS | The W27 intake issued a provider code for a $200k, two-year Activate offer. AWS verified the linked Molterra account. | Enter the latest round’s actual close or public-announcement month and year, submit for review, then verify the award in billing. |
| Expo | Application submitted against the free Molterra organization. Expo confirmed receipt. | Await its decision by email. |
| DocSend | YC application submitted in the up-to-$2M funding tier. The verification link led to account setup. | Complete the company account and review the annual plan before subscribing. |
| Neon | The formal program requires a paid organization. Neon’s YC representative received a request to review eligibility before upgrading. | Await the response before changing the plan. |
| PostHog | The US Cloud offer recognized the existing Molterra organization and asks for a paid plan with billing details. | Confirm metered billing limits before enabling the plan. |
| Vercel | The correct team is selected. The owner’s verified email does not match the company domain required by the application. | Use a verified company-domain team owner. Review Flex terms when offered. |
| GitHub | Submitted the $10,000 GitHub for Startups application for the [Molterra enterprise](https://github.com/enterprises/molterra) on December 10. GitHub displayed its [application confirmation](https://github.com/enterprise/startups/thanks). | Await review. GitHub says accepted applicants receive next steps by email within 2–4 business days. Record the award once it appears in enterprise billing. |
| Sentry | Sentry received the W27 claim and founder proof, with a request to match the existing corporate account. | Confirm the organization slug and posted credit. |
| HubSpot, Fillout, Uizard, Autosana | HubSpot and Fillout verified the company email. Password setup remains for both and for Autosana. Uizard requires Microsoft Authenticator. | Complete the corporate sign-in and verify each discount at billing. |

## First actions

| Order | Who | Action | What to verify |
| --- | --- | --- | --- |
| 1 | Engineering | Match the OpenAI YC application to the organization that holds the existing API grant. Continue using the existing Devin workspace. | Record the available balance, eligible products and expiry in the billing tracker. Molterra already has an OpenAI API grant. |
| 2 | Platform | Price the existing Vercel development project and its dedicated Neon database together. | Confirm which account is billed for Neon, whether credits apply through Vercel Marketplace, and who can accept the Marketplace terms. Use the planned free database while it meets the pilot’s needs. [Hosted development setup](../development.md#hosted-development-database) |
| 3 | Product operations | Check whether the PostHog offer unlocks a second project for consumer development. | Provision a separate project only after confirming capacity. Verify the closed event schema, retention and deletion before sending events. [Analytics setup](../analytics.md#provision-the-dashboard) |
| 4 | Product lead and partnerships | Track prospective merchants, their checkout systems, the next conversation and who can authorize the study. Use the current CRM if it does this already. | One merchant agrees in writing to the field, purpose, cohort and counting method. Start with warm introductions and the existing calendar. [Merchant pilot issue](https://github.com/Molterra/molterra-data-platform/issues/18) |
| 5 | Foundry owner | Compare the existing Palantir order with the Bookface offer and verify development-stack access. | Confirm the signed fee, credited services, expiry and the administrator for the existing enrollment. Run the ontology and deletion checks on synthetic records. [Foundry setup](../foundry/README.md) |

## Build and operate the product

| Deal | Offer and eligibility | Molterra use and decision |
| --- | --- | --- |
| [OpenAI](https://bookface.ycombinator.com/deals/1597) | W27 qualifies to apply for up to $500k of API or Codex usage over 12 months, issued in $100k tranches based on use. The listing also offers six months of ChatGPT Business for up to ten seats. | Apply to the organization that owns the existing API grant. Verify how the grants interact and which spend qualifies. Use Codex for reviewed repo changes and synthetic test fixtures. Check seat renewal separately. |
| [Devin](https://bookface.ycombinator.com/deals/3210) | YC batches from spring 2026 onward get $15k in credits, then 50% off the first $100k of subsequent spend. Covers Cloud, CLI, Desktop and Review/Automations. | Molterra already uses Devin. Check the existing workspace’s usage and allowances at renewal. Spending beyond the initial credits still incurs a bill. |
| [Neon](https://bookface.ycombinator.com/deals/2269) | Up to $100k for YC companies or alumni, awarded at Neon’s discretion after verification. | First database priority. Match the award to the dedicated consumer Postgres project and its billing channel. Test migrations, restore and erasure before live enrollment. |
| [Vercel](https://bookface.ycombinator.com/deals/922) | Up to $30k in Flex Commit credits for one year for Series A or earlier. Enterprise access ends at depletion or the end of the year. | Apply against the team that owns consumer development if eligible usage warrants it. Price the project after expiry and verify third-party Marketplace coverage separately. |
| [PostHog](https://bookface.ycombinator.com/deals/687) | YC offer lists $50k of credits per year for eligible companies with up to $25M raised. Token-priced AI tools are excluded. | Use for optional, content-free offer and credit funnels. Keep session replay off. The grant’s value depends on obtaining the dedicated project slot. |
| [Palantir](https://bookface.ycombinator.com/deals/3080) | Startup tier lists a $10k annual license and $50k in credits, with a separate $40k YC bonus listed. Admission is case by case, with limited places. | Reconcile against the existing order before budgeting either amount. Confirm how the bonus applies. Foundry/AIP supports the research ontology once access and deletion are verified. |
| [GitHub](https://bookface.ycombinator.com/deals/1207) | $10k of platform credits. Enterprise Cloud licensing is required. Eligible products include Actions larger runners and Codespaces. | Compare expected CI and seat costs with the current organization plan. Adopt Enterprise only if the included services and renewal price justify the switch. |
| [Sentry](https://bookface.ycombinator.com/deals/131) | W27 offer is $50,001 in credit over 24 months, once per YC company. | At physical-device QA, use synthetic crashes to verify error reporting and payload scrubbing. Keep receipts, source identifiers, request bodies and participant data out of crash reports. |
| [Anthropic](https://bookface.ycombinator.com/deals/2153) | Current-batch listing shows $30k of API credits and $30k of Claude Team extra-usage credits, each valid 12 months. Confirm W27 allocation at application. | Check existing Claude Code usage before applying. API credit can cover eligible Claude Code use. Verify Team seat costs separately. |
| [Expo](https://bookface.ycombinator.com/deals/340) | Up to $1k per month for 12 months for new or existing accounts, once per company. Unused monthly amounts lapse. | Reserve for a real EAS build or update workload on the Expo prototype. The shipping SwiftUI app uses the native Xcode/TestFlight pipeline. |
| [AWS Activate](https://bookface.ycombinator.com/deals/3) | Current-cohort base offer up to $200k, with a two-year redemption window from cohort start and three years to use the credits. Additional awards have workload and usage conditions. | AWS has already issued credits to Molterra. Check the balance and expiry if a service needs AWS. The pilot already has a hosting and database plan. |

## Recruit the merchant, test the product and reach buyers

The first sales outcome is a merchant who can identify an enrolled shopper and authorize the agreed study. Later buyer discovery can use business contact details and synthetic examples. The pilot names Molterra as the research recipient. A buyer delivery requires its own rights, purpose, terms and deletion path. [Pilot milestones](../architecture.md#pilot-decisions-and-evidence)

| Deal | Offer and eligibility | When to use it |
| --- | --- | --- |
| [HubSpot](https://bookface.ycombinator.com/deals/142) | Free CRM available. Pre-seed through Series A can apply for up to 90%, 50% and 25% off eligible Professional or Enterprise subscriptions in years 1–3. Existing customers qualify only for eligible new products or upgrades. | Default if the team needs a CRM. Track merchant outreach and buyer discovery separately. Consider an annual upgrade when a specific reporting or sales workflow needs it. |
| [Cal.com](https://bookface.ycombinator.com/deals/1507) | During the active batch, any plan is free for 12 months. After the batch, the offer is 50% off for 12 months. The solo plan is ordinarily free. | Use the team offer when several people need to share merchant demos or research interview slots. |
| [Fillout](https://bookface.ycombinator.com/deals/2459) | Starter tier is free for life under the listing. | Run a short comprehension survey on synthetic offer screens. Ask who receives the category and when the credit appears. Keep checkout details and participant account identifiers out of the form. |
| [Common Paper](https://bookface.ycombinator.com/deals/1921) | 20% off any plan for 12 months. Sign up during the active batch for the first three months free, followed by the discount. Confirm the W27 redemption window. | Use if partnerships needs agreement tracking. Have counsel specify the source rights, cohort, field, retention and deletion duties in the pilot agreement. |
| [Apollo](https://bookface.ycombinator.com/deals/811) | 50% off year one on annual Basic or Professional, up to five seats. New corporate-email customers with 20 or fewer employees. | Check the existing Apollo account’s billing status before assuming eligibility. Use for named business buyers or merchant operators once warm outreach stops filling interviews. |
| [Openmart](https://bookface.ycombinator.com/deals/2341) | 30% discount for YC founders selling to SMBs. The listing separately advertises a plan starting at $209/month for companies with under $3M raised. Confirm which rate applies. | Use if the bottleneck is finding local merchants in the target geography. Check a small sample for checkout-system fit before subscribing. |
| [Loops](https://bookface.ycombinator.com/deals/1215) | One year free for any YC batch, up to 25,000 contacts with unlimited sends to those contacts. | Use for opt-in launch updates or partner follow-up when the list warrants it. Keep study invitations and participant data in their approved channels. |
| [DocSend](https://bookface.ycombinator.com/deals/503) | Eligible new customers and active founders. For seed companies with up to $2M raised, Standard or Advanced is 90% off for one year. Higher funding tiers have smaller discounts. | Use for controlled sharing of a synthetic buyer demo or diligence deck when the team needs access controls. Confirm the company’s funding tier and renewal price first. |

## Compliance and real rewards

| Deal | Offer and eligibility | Decision before spend |
| --- | --- | --- |
| [Drata](https://bookface.ycombinator.com/deals/1283) | $5k off annual list price in each of the first two years. | Reconcile Molterra’s existing Drata account, service scope and renewal first. Ask whether the credit applies to that agreement. |
| [Vanta](https://bookface.ycombinator.com/deals/567) | Listing gives eligible startups with under $1M ARR or fewer than 20 employees first-year prices of $7,200 for Core and $9,600 for Plus. | Compare an itemized quote with Drata only if the current service leaves a gap. Confirm whether the privacy framework, evidence export and audit are included. |
| [Rhymetec](https://bookface.ycombinator.com/deals/2105) | Current-batch offer of $10k for 90 days of SOC 2 Type 1 readiness, monitoring and third-party audit. | Evaluate if the team needs an operator and auditor. Compare scope, handoff and access to evidence before funding overlapping work. [Vendor evaluation criteria](../privacy-security-register.md#vendor-options) |
| [Stripe](https://bookface.ycombinator.com/deals/98) | W27 listing advertises $40k in credits. Coverage varies by product. The Treasury cash incentive has separate conditions. | Check the existing startup fee offer and dashboard balance. Before choosing a payout rail, confirm in writing which Connect or payout fees qualify and price a small withdrawal. TestFlight credits stay simulated. [Real-rewards milestone](../architecture.md#the-transaction) |

## Team operations, design and support

| Deal | Offer and eligibility | When it earns a place |
| --- | --- | --- |
| [Slack](https://bookface.ycombinator.com/deals/1235) | 25% off eligible monthly or annual Pro or Business+ upgrades for 12 months, for companies with up to 200 staff. | Check the current workspace plan as people join. Apply if message history or integrations justify paid seats. |
| [Notion](https://bookface.ycombinator.com/deals/1638) | Business with Notion AI is free for 12 months under the YC offer. | Use if the team needs a shared home for onboarding and merchant playbooks. Link to the repo for product decisions and runbooks. |
| [Linear](https://bookface.ycombinator.com/deals/836) | 100% off Business for 12 months for companies with fewer than 50 employees. New workspaces and those that have always used the free plan qualify. Limit one offer per workspace. | Track pilot milestones, owners and deadlines. Link engineering tasks to the corresponding GitHub issues and PRs. |
| [Granola](https://bookface.ycombinator.com/deals/3582) | Current batch gets 12 months of Business for the whole team. | Check whether the offer applies to the current workspace before the next renewal. Obtain permission before recording interviews and agree on who may access notes. |
| [Uizard](https://bookface.ycombinator.com/deals/1344) | Active YC founders get 12 months of Pro free. | Use if product needs a clickable mockup to compare consent wording before a SwiftUI change. Use sample offers. |
| [Autosana](https://bookface.ycombinator.com/deals/3618) | 50% off six months, capped at $6k in credits, including help setting up initial mobile end-to-end tests. | Consider when a specific device flow escapes the existing Xcode tests, such as opening an expired offer from a push. Test against synthetic staging. |
| [Pylon](https://bookface.ycombinator.com/deals/3297) | All YC companies can get 10% off any plan, with a seven-day trial. | Use when partner support spans several shared channels and the owner cannot reliably track requests in the existing inbox. Start with business contacts and redacted examples. |

## Recording a claim

The product lead owns this list until the relevant area has an owner. Before activating an offer, record the company account, current plan, expected eligible spend, required cash commitment and renewal price in the billing tracker. After approval, add the **actual** credit balance, expiry and person responsible for reviewing it. Use the vendor’s current billing dashboard for balances and the linked listing for redemptions. Keep codes, account IDs and signed agreements in their restricted systems. [Team ownership](../team.md)

The selection covers offers tied to this product’s current stack, pilot or next commercial milestone across a catalog of more than 2,000 listings. Competing CRMs, additional clouds and broad outbound tools can wait until a named need justifies the switch. Review the links and terms again when the pilot adds its first live merchant, payout rail or external buyer.
