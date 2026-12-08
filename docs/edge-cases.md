# Edge cases and open problems

A living list of problems with the product, the data or the business that we have not solved yet. Each entry says what could go wrong, gives a concrete example, records what we already know, and collects candidate workarounds. The aim is to move every entry towards a decision, an experiment or an accepted risk.

## How to add or update an entry

- Give it the next `EC-NN` ID and keep IDs stable so issues and pull requests can reference them.
- Write the problem as a question someone could answer, then a short example with numbers where possible.
- Under **What we know**, cite the source: a repo doc, a founding-materials file, or a named conversation. Mark your own reading as *inference*.
- Under **Candidate workarounds**, list options, not decisions. When the team decides, record it under **Decision** with the date and link the PR or ADR.
- Update the status in the index: `Needs more research`, `Open`, `Partly answered`, `Experiment planned`, `Decided` or `Accepted risk`.
- New concerns that still need research go in the [Needs more research](#needs-more-research) table with status `Needs more research`. To promote one, keep its ID, write a full section for it and move its row to the index.

Founding-materials files live in the founding team's shared folder, not in this repo. Their examples use fictional records unless stated otherwise. Numbers in this file's examples are illustrative unless a source is cited for them.

## Index

| ID | Question | Area | Status |
| --- | --- | --- | --- |
| [EC-01](#ec-01) | How much history and how many observations make a study worth paying for? | Buyer package | Open |
| [EC-02](#ec-02) | What business decision does each buyer pay to improve, and what does Molterra need to be a business? | Business | Partly answered |
| [EC-03](#ec-03) | Why build stories only around changes in habit, when stable habits and their reasons may also be valuable? | Research design | Open |
| [EC-04](#ec-04) | Do referrals produce clusters of similar people that look like a trend? | Sampling | Open |
| [EC-05](#ec-05) | Are the people willing to share for a few dollars different from the population buyers care about? | Sampling | Open |
| [EC-06](#ec-06) | Does the reward change the purchase it is supposed to measure? | Measurement | Open |
| [EC-07](#ec-07) | Can Molterra observe activity in other apps, such as Apple Pay, Strava or notifications? | Platform | Partly answered |
| [EC-08](#ec-08) | Does the pilot field carry anything a buyer would pay for? | Buyer package | Open |
| [EC-09](#ec-09) | Is the buyer the strategy names first actually in the pipeline? | Business | Open |
| [EC-12](#ec-12) | How many enrolled purchases will ever produce an offer? | Data | Open |
| [EC-15](#ec-15) | What happens if the source reference key has to change? | Security | Open |
| [EC-16](#ec-16) | What is the reward, and can a contributor actually cash it out? | Contributors | Open |
| [EC-17](#ec-17) | Can a shopper buy, accept the offer, refund and keep the credit? | Fraud | Open |
| [EC-18](#ec-18) | Should a small partial refund cancel the whole offer? | Data | Open |
| [EC-19](#ec-19) | Whose purchase is it when two people share one merchant customer profile? | Consent | Open |
| [EC-21](#ec-21) | Does the 24-hour expiry favour people who check their phone often? | Sampling | Open |
| [EC-22](#ec-22) | Is "kept 30 days" true everywhere the data lives? | Privacy | Open |
| [EC-24](#ec-24) | Does a study link one person's records across settings, or not? | Product | Open |
| [EC-26](#ec-26) | Will people change how they shop to trigger more paid offers? | Measurement | Open |

The concerns under [Needs more research](#needs-more-research) (EC-10, 11, 13, 14, 20, 23 and 25) are still real concerns, but need more research before they become full entries.

---

<a id="ec-01"></a>
## EC-01 · How much history and how many observations make a study worth paying for?

**Example.** A hedge fund wants to know whether shoppers who traded down to a store-brand coffee kept buying it. We deliver 6 qualifying shoppers, of whom we can follow 4, and 2 switched. That is honest, but a fund modelling one listed company's quarterly sales would want thousands of observations across several years of comparable quarters before testing it against its existing forecast. We have weeks.

**Why it matters.** History cannot be collected retroactively in real time, and a buyer's minimum sample decides whether a study is sellable at all. If the bar is years and thousands, the first revenue depends on buyers with a lower bar.

**What we know**
- A Citadel Securities researcher said a panel of 1,000+ would be too small for the public-company signals he had in mind. This is one use case, not a universal minimum. (*Hedge funds and global research networks – What researchers need*)
- Millennium asked for at least a few years of point-in-time history. Capital Fund Management asked about participant counts and years of coverage. (*same file*)
- Researchers asked for usable counts, not headline reach: verified contributors and contributors with usable records in the last 30 days. (*same file*)
- The Citadel memorandum lists the minimum information for an assessment: coverage dates and continuity, a field dictionary, event, collection and availability timestamps, revision history, duplicate and refund treatment, missingness, incentive rules and consent scope. (*Citadel Securities – Partnership Memorandum*)
- The delivery plan proposes a monthly table for a three-, six- or twelve-month window showing the earliest usable event, distinct contributors and gaps, and a 60-minute delivery target. (*Historical Coverage and Delivery Plan*)
- A study is only worth extending if it improves a buyer's frozen baseline forecast on held-out dates. (*What researchers need*)

**Candidate workarounds**
- Agree the minimum sample, history window and success test with each buyer before recruiting, and write them into the evaluation scope.
- Sell first to buyers with a lower bar: a brand's insights lead asking one promotion question in one market may need dozens of households, not thousands (*inference*; Consumer Strategy's worked example uses 15 to 20 households). *Inference:* hedge-fund revenue nowcasting is a later market.
- Backfill with participant-authorized historical exports, labelled with their own availability dates so they never leak into earlier research windows.
- Always report the denominator: qualified, followed, unresolved.

**Decision.** None yet.

---

<a id="ec-02"></a>
## EC-02 · What business decision does each buyer pay to improve, and what does Molterra need to be a business?

**Example.** A grocery brand ran a 20%-off promotion and sales rose. Its insights lead wants to know whether the new buyers stayed after the promotion ended, to decide whether to repeat it. A hedge fund asks a different question about the same receipts: will this company's quarterly sales beat analyst expectations? Same data, two products, two prices, two definitions of "good enough".

**Why it matters.** Without a named decision, a study becomes interesting data that nobody renews. Each buyer type implies different sample sizes (see EC-01), latency, exclusivity and legal exposure.

**What we know**
- The first commercial study Arjun proposes is one grocery brand, one market: did shoppers who tried a cheaper replacement buy it again once the promotion ended? (*The idea and how it works*)
- A fund's frame is improving a sales forecast relative to expectations. (*What researchers need*)
- Molterra's own condition for a business: the shopper finds it worthwhile to contribute again and the buyer pays for the next study. (*The idea and how it works*)
- The source library holds 11 nonbinding letters (Citadel Securities, Advent, Aiso, Balyasny, Kpler, Millennium, Moody's, OC&C, Skift, Squarepoint, WorldQuant). They create no duty to buy, fund or supply data. (*the letters in the source library*)

**Candidate workarounds**
- For each buyer conversation, write down the decision, who makes it, how often and what it is worth, before designing the study.
- Pick one buyer type for the first paid study and say no to the others until it renews.
- Track the two business tests from the start: contributor repeat rate and buyer renewal.

**Decision.** None yet.

---

<a id="ec-03"></a>
## EC-03 · Why build stories only around changes in habit, when stable habits and their reasons may also be valuable?

**Example.** Priya has bought the same oat milk at the same store every week for two years, even after a 15% price rise. Nothing changed, so a switch-focused study ignores her. Yet "why loyal buyers absorb a price rise" is exactly what the brand's pricing team wants to know. Separately, from 40 weeks of receipts a model might infer that she shops for a household of four with a toddler. Is that a finding we can sell?

**Why it matters.** Most purchases are routine. If only switches count, most contributions never become part of a study (cost without value), and we miss loyalty, price tolerance and routine questions buyers may pay for. But reasons for routine choices are often post-hoc, and reasons a model infers are guesses about a person.

**What we know**
- The founding materials centre on switching: brand switches after a promotion, trade-downs, replacements after a return. (*The idea and how it works*; *Consumer Strategy*; *Historical Coverage and Delivery Plan*)
- Staying is already treated as a valid outcome: equal rewards for staying, buying nothing or giving an unwelcome reason. (*Consumer exploitation – Consent, compensation and recourse*) "I didn't buy coffee this time" is useful when the shopping occasion is known. (*Consumer Strategy*)
- Reasons are asked only when the record leaves a real question open, and the person can skip. (*The idea and how it works*)
- Buyers must be told which fields come from a record, a consumer's answer or a model. (*Citadel Securities – Partnership Memorandum*)

**Candidate workarounds**
- Treat "no change" as a first-class outcome and design at least one study around habit and price tolerance, such as loyal buyers after a price rise.
- Ask about a routine purchase at a natural moment, such as after a price change, rather than every week, to limit burden and rationalization.
- Keep model-inferred reasons or traits labelled as inference, never mixed with contributor statements. Do not infer sensitive traits (health, household composition) without a named purpose and permission.

**Decision.** None yet.

---

<a id="ec-04"></a>
## EC-04 · Do referrals produce clusters of similar people that look like a trend?

**Example.** One enthusiastic early contributor refers 12 colleagues from the same office. They all buy lunch at the same three places and switched to the same new salad chain last month. In a panel of 60, that cluster is 20% of contributors and creates a "switch to the new chain" signal that is really one friend group.

**Why it matters.** Network-based growth is cheap, but it produces correlated observations. A buyer will treat them as independent, and the error is invisible unless we record who came from whom.

**What we know**
- Consumer Strategy postpones referrals until people return on their own, and credits a referral only after the invited household independently opts in and contributes.
- It records each household's recruitment channel and whether the team already knew the participant, and warns that "a cheap recruitment source can make an expensive research mistake."
- No rule yet caps how much of a study can come from one referral tree. *(Inference: not addressed.)*

**Candidate workarounds**
- Record referral lineage (who invited whom) as a restricted field so clusters can be measured and disclosed.
- Cap the share of any study cohort that comes from one referrer or one channel, and report results with and without referred participants.
- Prefer recruitment channels that reach unconnected people (store placements, merchant confirmations) for buyer studies. Use referrals for product testing.

**Decision.** None yet.

---

<a id="ec-05"></a>
## EC-05 · Are the people willing to share for a few dollars different from the population buyers care about?

**Example.** A $3-per-contribution study for a premium grocer is recruited through a bargain-focused creator. Recruits are unusually price-sensitive and time-rich, so 45% of them switch to the store brand during a promotion, against perhaps 15% of the grocer's actual customers. The buyer sees a strong trade-down signal that comes from who we recruited, not from what shoppers did.

**Why it matters.** Small rewards select for people to whom a few dollars matter. Buyers already ask whether a panel represents the population. A biased panel answers that question badly, and weighting only helps for traits we measure.

**What we know**
- "A bargain-focused creator may recruit households unusually responsive to promotions." The guidance is to keep channel groups visible and show the buyer who is missing. (*Consumer Strategy*)
- A Millennium researcher asked whether the panel represents the population and whether its information is genuinely distinctive. (*What researchers need*)
- Compensation should recognize time and inconvenience, and Molterra should avoid becoming a lifeline for desperate households. (*Consumer exploitation*)
- Verification choices such as requiring a bank connection can exclude people who pay cash. (*Consumer exploitation*, "Excluding people who pay cash")

**Candidate workarounds**
- Collect a few non-sensitive profile fields (region, household size, income band) with consent, and compare the panel with census or established panels before every study.
- Report results by recruitment channel and weight only on traits we measure. Say which groups are missing.
- Test whether reward size changes who joins: run two reward levels in the same channel and compare who enrolls.

**Decision.** None yet.

---

<a id="ec-06"></a>
## EC-06 · Does the reward change the purchase it is supposed to measure?

**Example.** A $10 burger feels like a $9 burger when sharing the receipt pays $1, so a borderline buyer goes ahead. Or a shopper chooses the enrolled merchant over its competitor because only that purchase earns a credit. Either way, the data now shows more purchases at the enrolled merchant than would have happened without Molterra.

**Why it matters.** This is an observer effect. If enrollment shifts where or whether people buy, every study built on enrolled merchants overstates them. The first pilot ties offers to one merchant's checkouts, which is exactly where this would show up.

**What we know**
- Paying only for a brand switch "encourages a person to describe a switch or even to buy something they would otherwise skip." The proposed fix is equal rewards for every eligible answer. (*Consumer exploitation*)
- Consumer Strategy asks about the next category purchase "wherever it took place, including a competing store," and pays the same for "I didn't buy" when the occasion is known.
- Reward size relative to basket size, and purchase behaviour before versus after enrollment, are not addressed. *(Inference.)*

**Candidate workarounds**
- Pay for the contribution, not the purchase: the same reward whether the shopper bought, skipped or bought elsewhere, including competitors.
- Keep rewards small relative to a typical basket and say so in study disclosures.
- Measure the effect: compare each participant's purchase frequency at the enrolled merchant before and after enrollment, and compare enrolled shoppers with similar non-enrolled shoppers using the merchant's aggregate data, if the merchant agrees.
- Do not let the reward be spent at the enrolled merchant.

**Decision.** None yet.

---

<a id="ec-07"></a>
## EC-07 · Can Molterra observe activity in other apps, such as Apple Pay, Strava or notifications?

**Example.** A participant pays with Apple Pay at a coffee shop, logs a run in Strava and gets a delivery app's "your order is on its way" notification. The idea is that Molterra notices all three and offers to pay for each. On iPhone it cannot see any of them on its own.

**Why it matters.** Automatic capture would make contributing effortless and data dense. Without it, every contribution needs a merchant signal or a deliberate action by the participant, which limits volume and adds friction.

**What we know** (from [ios-sources.md](ios-sources.md) unless noted)
- **Notifications:** an iPhone app receives only its own notifications and cannot read the general notification feed.
- **Apple Pay and Wallet:** a user-configured Shortcuts automation can fire on a selected card tap. It cannot confirm the purchase completed, reveal items or cover online checkouts. Apple limits sharing data obtained through Apple Pay with third parties.
- **FinanceKit:** needs an Apple entitlement for approved financial-management apps and covers eligible Apple Card, Apple Cash and Savings accounts in the US. Excluded from the pilot.
- **Bank feeds (Plaid):** refresh one to four times a day. Possible later for retrospective reconciliation if rights permit, but not at checkout time.
- **Fitness and health:** WHOOP's standard API terms prohibit selling or licensing its data to third parties even with consent. Apple prohibits selling HealthKit data to brokers. Both are excluded from the paid catalog. Strava has not been assessed. *Inference:* expect similar restrictions, but its API agreement needs checking before any use.
- **Device and app usage:** Apple's Screen Time APIs are for people managing their own use and are excluded from buyer research. (*How I would collect opt-in signals*)
- Apple prohibits requiring tracking or notification permissions to receive compensation. (App Review §5.1.2)

**Candidate workarounds**
- Merchant-sourced signals: the merchant recognizes an enrolled checkout and sends a signed, opaque reference. This is the current pilot design. ([square-intake.md](square-intake.md))
- Participant-selected evidence: share-sheet items, one receipt photo or file, or manual entry, parsed on the device.
- Wallet tap as a reminder only: the participant sets up a local automation that opens the Molterra inbox. It never counts as evidence.
- Later, with rights: participant-linked bank or card accounts for after-the-fact reconciliation, with source age measured.

**Decision.** Partly decided: background collection of notifications, bank feeds, health and wearable data is out of scope ([product overview](product/overview.md#what-we-are-not-building)).

---

<a id="ec-08"></a>
## EC-08 · Does the pilot field carry anything a buyer would pay for?

**Example.** The pilot merchant is a neighbourhood grocer. Of 200 accepted offers, about 190 say "groceries" and the rest say "other" because people were unsure which to pick (*inference*). The dataset restates the merchant's type, which we already knew.

**Why it matters.** The pilot can show that people understand the offer, how fast offers arrive and how many accept. It cannot show that the data is worth buying. If its results are presented as early evidence of data value, buyers and investors would be misled.

**What we know**
- The category is one of four values: `groceries`, `transport`, `dining`, `other`. ([packages/db/schema.ts](../packages/db/schema.ts))
- The shopper supplies the category when accepting, and nothing checks it against the order. (`parseDecision` in [apps/api/server.ts](../apps/api/server.ts); *How I would collect opt-in signals*: "Today the service accepts a category the shopper supplies.")
- Square exposes order itemization, but the adapter does not fetch or keep it. ([ios-sources.md](ios-sources.md), [square-intake.md](square-intake.md))
- The first commercial study needs much more: alternatives considered, price, brand and a later purchase. (*01 – The business we are building*; *The idea and how it works*)

**Candidate workarounds**
- State in the pilot docs that it tests consent, latency and uptake only, not data value.
- Choose a pilot merchant whose purchases span categories, such as a convenience store or café, so the answer varies.
- Add a second field before claiming any data value, for example "did you switch brand? yes/no" or one line item.

**Decision.** None yet.

---

<a id="ec-09"></a>
## EC-09 · Is the buyer the strategy names first actually in the pipeline?

**Example.** The strategy's first buyer is a grocery brand's consumer insights lead deciding whether to repeat a promotion. The source library holds nonbinding letters from 11 firms: funds (Citadel Securities, Balyasny, Millennium, Squarepoint, WorldQuant), research and data firms (Moody's, Kpler, Skift), consultancies and investors (OC&C, Advent) and an AI shopping company (Aiso). None is a grocery or consumer-goods brand, even though the outreach index does include consumer brands. The funds have the highest bar: a 1,000+ panel and years of history (see EC-01).

**Why it matters.** We could build study features for a buyer who has not asked for them, while the buyers who have engaged need things the pilot is furthest from delivering.

**What we know**
- Consumer Strategy names the "consumer insights lead at one grocery brand" as the first buyer, and asks for a named budget owner and decision date before building.
- All 11 letters are nonbinding. (*the letters in the source library*; *Outbound correspondence index*)
- Fund researchers' stated needs are in *Hedge funds and global research networks – What researchers need*.

**Candidate workarounds**
- Before building study features, get one named grocery-brand budget owner with a decision date.
- Or change the stated first buyer to match the pipeline, and accept the higher bar that comes with it.

**Decision.** None yet.

---

<a id="ec-12"></a>
## EC-12 · How many enrolled purchases will ever produce an offer?

**Example.** An enrolled shopper buys at the pilot merchant 10 times in a month. Square attaches a customer to the payment only when the shopper uses loyalty, an emailed receipt or a saved card. Suppose that happens 3 times. They get 3 offers, and the panel fills up with loyalty-program users (*inference*: Square attachment rates are not in the materials).

**Why it matters.** Coverage is lost silently, and the loss is not random. The health counters only show it as `ignored.no_customer`.

**What we know**
- The adapter drops a payment with no `customer_id`. ([packages/sources/square.ts](../packages/sources/square.ts))
- `linkSource` exists, but the enrollment flow that would call it is unbuilt. ([square-intake.md](square-intake.md))
- A merchant "with no dependable way to match the shopper" cannot support this experience. ([architecture.md](architecture.md))

**Candidate workarounds**
- Before signing a merchant, measure the share of its payments that carry a `customer_id` from a week of sandbox or real payment metadata.
- Design enrollment so the shopper links their own account, for example a QR code at the till that creates the Square customer link. Molterra never receives a customer list.
- Report offers per enrolled checkout as a pilot metric.

**Decision.** None yet.

---

<a id="ec-15"></a>
## EC-15 · What happens if the source reference key has to change?

**Example.** `SOURCE_REFERENCE_KEY` appears in a CI log. Rotating it changes every stored digest: refunds miss their offers, participant links stop matching, and a later update to an offered payment could create a second offer and credit. Not rotating it leaves a compromised key in place.

**Why it matters.** Every secret needs a rotation path before live intake. Here, rotating the key also breaks deduplication, which protects the ledger.

**What we know**
- "`SOURCE_REFERENCE_KEY` cannot be rotated in place … That is not built." ([square-intake.md](square-intake.md))
- OPEN-02 lists secret rotation as open work. ([privacy-security-register.md](privacy-security-register.md))

**Candidate workarounds**
- Versioned keys: store the key version with each digest and check both old and new keys while old offers age out.
- Add the rotation drill to OPEN-01 or OPEN-02 before live intake.

**Decision.** None yet.

---

<a id="ec-16"></a>
## EC-16 · What is the reward, and can a contributor actually cash it out?

**Example.** The materials quote four reward levels: $0.25 in the repo, $1 plus $0.50 in the business doc, $1.50 in the engineer brief and $3 in Consumer Strategy. At $0.25 with a hypothetical $5 cash-out minimum, a shopper needs 20 accepted offers before seeing any money. Many will leave with balances they can never collect.

**Why it matters.** Comprehension and uptake measured at $0.25 do not tell us about $3. Uncollectable balances turn a clear offer into a loss for the participant, and may become a liability for Molterra (*inference*).

**What we know**
- `pilotRewardCents = 25`. ([packages/contracts/demo.ts](../packages/contracts/demo.ts))
- *Founding Engineer Brief*: $1.50 for an eligible receipt. *Consumer Strategy* p10: each contribution pays $3.
- "Minimum balances, payout fees, expiring credits" can turn a clear offer into an unexpected loss. (*Consumer exploitation*)
- Stripe minimums and fees affect micropayments. ([architecture.md](architecture.md))

**Candidate workarounds**
- Choose one reward basis per pilot and test at that level.
- Choose a payout rail with no minimum, or no-minimum cash-out.
- Write a dormant-balance policy before the first real reward (OPEN-07).

**Decision.** None yet.

---

<a id="ec-17"></a>
## EC-17 · Can a shopper buy, accept the offer, refund and keep the credit?

**Example.** With a $3 reward, someone buys a $1 item, accepts the offer, then asks for a refund. The credit stands. Ten times a day at a friendly café, or with a colluding cashier, that is $30 a day from real, signed merchant events.

**Why it matters.** Fake receipts are a known risk. This one uses legitimate events, so signature checks do not catch it. It matters as soon as rewards are real.

**What we know**
- A refund after the participant decided is ignored, and "the decision and its single credit stand." ([square-intake.md](square-intake.md); *How I would collect opt-in signals* p4)
- Abuse through legitimate refunds is not addressed.

**Candidate workarounds**
- Keep credits pending until the merchant's refund window has passed, then make them withdrawable.
- Flag participants with repeated refund-after-accept.
- Cap offers per participant per merchant per day.

**Decision.** None yet.

---

<a id="ec-18"></a>
## EC-18 · Should a small partial refund cancel the whole offer?

**Example.** A shopper buys $62 of groceries and returns a $3 item an hour later. Any refund that is pending or completed withdraws the pending offer, whatever the amount. People who return things routinely lose offers and are under-represented in the panel.

**Why it matters.** This is a quiet selection bias, and it also frustrates participants.

**What we know**
- The adapter treats every effective refund the same. ([packages/sources/square.ts](../packages/sources/square.ts); [square-intake.md](square-intake.md))
- Partial and full refunds are not distinguished.

**Candidate workarounds**
- Inside the adapter, which sees both amounts, compare the refund with the payment and withdraw only on a full or near-full refund. Pass on a boolean only, so no amount is stored.

**Decision.** None yet.

---

<a id="ec-19"></a>
## EC-19 · Whose purchase is it when two people share one merchant customer profile?

**Example.** A couple shares one loyalty phone number at the grocer, so both partners' purchases attach to one Square customer. Only one partner enrolls. The other partner's purchase triggers an offer to the enrolled one, who then sells the category of someone else's purchase. A sensitive purchase could also be revealed this way.

**Why it matters.** Consent comes from the wrong person, and the data describes someone who never agreed.

**What we know**
- "A subject can be linked to one participant at a time." ([square-intake.md](square-intake.md))
- Shared accounts and phones are discussed in general. (*Consumer exploitation* p4; *Data exploitation* p2)
- The merchant-profile case is not addressed.

**Candidate workarounds**
- Ask at enrollment: "Is this profile used only by you?"
- Add a "this wasn't me" decline reason that excludes the record.
- Keep push copy generic.

**Decision.** None yet.

---

<a id="ec-21"></a>
## EC-21 · Does the 24-hour expiry favour people who check their phone often?

**Example.** Someone does a Saturday grocery shop and opens the app on Monday. The offer has expired, and an event older than 24 hours is dropped at the adapter anyway. Older or less-connected shoppers are under-sampled.

**Why it matters.** Expiry quietly shapes who is in the panel, which feeds the representativeness questions in EC-05.

**What we know**
- Offers expire 24 hours after receipt, and events older than 24 hours are ignored. ([square-intake.md](square-intake.md))
- Architecture asks to count people who never open an offer. ([architecture.md](architecture.md))

**Candidate workarounds**
- Treat expiry as a pilot variable, for example 24 against 72 hours.
- Report the share of offers that expire, split by recruitment channel.

**Decision.** None yet.

---

<a id="ec-22"></a>
## EC-22 · Is "kept 30 days" true everywhere the data lives?

**Example.** On day 31 the category is gone from Postgres, but it is still in a backup and in a Foundry dataset waiting for hard deletion. Related traces without content also persist: analytics events already sent, and purchase digests. The participant was told "kept 30 days".

**Why it matters.** Deleting data on time is a general requirement, not a one-off fix. It is easy to get right in the main database and fiddly everywhere else: backups, downstream copies, vendors and derived datasets. Each new place data flows to needs its own deletion path, a measured delay and a test. If the promise on the offer screen is not literally true, that is a trust and legal problem.

**What we know**
- The retention sweep deletes due categories on schedule and alerts on overdue rows. ([privacy-security-register.md](privacy-security-register.md))
- Erasure does not reach backups (OPEN-03) or PostHog events already sent (OPEN-04). ([privacy-security-register.md](privacy-security-register.md) "What erasure keeps")
- In Foundry, access is removed first and hard deletion follows on a schedule that has not been measured. ([foundry/data-flow.md](foundry/data-flow.md))
- Purchase digests stay with their offer until the participant's account is erased. ([square-intake.md](square-intake.md))

**Candidate workarounds**
- Keep an inventory of every place a contributed field can live, each with its own deletion path, maximum delay and a test. Add a row whenever a new destination is added.
- Reword the offer to match reality, for example "removed from active systems after 30 days; backups expire within N days".
- Set a backup expiry, and measure the time from Foundry tombstone to hard deletion before going live.

**Decision.** None yet.

---

<a id="ec-24"></a>
## EC-24 · Does a study link one person's records across settings, or not?

**Example.** The vision's advantage is "a continuing record of the same person's decisions across settings", with agent memory drawn from that person's ontology. Joining one participant's grocery, banking, telecom and travel records builds exactly the dossier the risk docs warn about. Agent memory is also an individual-level output, while the AIP design says no individual-level output leaves Foundry.

**Why it matters.** This is the product's central design choice, and it decides the privacy model, the identifiers we use and what buyers can receive. The documents currently point both ways.

**What we know**
- *Molterra Vision and Operating Model*: the same person's decisions across settings.
- *Generalist AI – Partnership Memorandum*: a history of the person across activities.
- *Data exploitation* p3: a study-scoped ID limits reuse across buyers.
- [foundry/aip.md](foundry/aip.md): "No individual-level output leaves Foundry."

**Candidate workarounds**
- Decide explicitly, and record it in an ADR. One option: no cross-study joins by default, with a separate "link my studies" grant.
- Or make memory a participant-directed product, kept apart from research licensing.
- Exclude in-home video until there is a bystander and child policy.

**Decision.** None yet.

---

<a id="ec-26"></a>
## EC-26 · Will people change how they shop to trigger more paid offers?

**Example.** A participant learns that each completed checkout at the enrolled store produces an offer. Instead of one $40 grocery run a week, they make four $10 trips, or buy a $1 item every morning, and get four or seven offers instead of one. Every purchase is real and correctly signed, so nothing looks wrong.

**Why it matters.** This is gaming within the rules, not fraud. In EC-06 the reward nudges a borderline purchase or the choice of store. Here the participant splits baskets and buys more often *in order to* earn. That inflates reward costs and corrupts what buyers pay for: how often and how much people buy. A frequency study built on gamed participants measures the reward scheme, not the shopper. Streaks and similar incentives make it worse (see [incentives](product/incentives.md)).

**What we know**
- Each eligible completed Square payment produces one offer: one with a receipt number and a linked customer, at the pilot merchant, created within 24 hours. Nothing in [square-intake.md](square-intake.md) or the code limits offers per participant per day or week.
- Duplicate events and retries never create a second offer or credit, but separate real purchases do. ([square-intake.md](square-intake.md); AGENTS.md "Money is a ledger")
- *Consumer exploitation* (p5, "Questions that change behavior") warns that people may "make a purchase merely to preserve a streak". It says a report should describe the incentive and frequency that could have influenced the observation.
- The same document (p6) warns that heavy-handed abuse screening punishes people with the least conventional records.
- EC-17 already proposes a daily cap per participant per merchant. A weekly or per-occasion cap would serve both entries.
- Related: [EC-06](#ec-06) (the reward nudges a purchase or a store choice), [EC-17](#ec-17) (refund-after-accept abuse).

**Candidate workarounds**
- **Pay per occasion, not per transaction.** Merge purchases at the same merchant within a window, for example 24 hours, into one offer. Cap paid offers per participant per week. This would replace EC-17's daily cap.
- **Pay for the study, not the checkout.** A fixed reward for a weekly check-in ("what did you buy this week, if anything?") removes the reason to split baskets.
- **A minimum amount, with care.** Square's payload includes the payment amount, but the adapter ignores it today. Passing a derived "above $X" flag would change the adapter's no-amounts rule and needs privacy sign-off. A minimum also creates a new threshold to game, and drops small-basket shoppers from the panel, as EC-18 does with returns.
- **Measure it.** Compare a participant's first weeks with their later weeks for a jump in offers. See EC-06 for comparisons that need the merchant's agreement. Flag gently, because abuse screening can punish unconventional but honest shoppers.
- **Disclose it to buyers.** Describe the incentive and offer frequency alongside any frequency result, and exclude flagged participants from frequency studies.
- **Don't reward volume.** Streaks and other incentives should count reporting, including "I didn't buy anything", never the number of purchases.

**Decision.** None yet.

---

<a id="needs-more-research"></a>
## Needs more research

These came from a skeptic review of the repo and founding materials in December 2026. They are still concerns, but each needs more research before it becomes a full entry: confirm the claim against its sources, understand the mechanism and find a realistic workaround. Source paths are given so the claim can be checked. Numbers in examples are illustrative unless a source is cited.

| ID | Concern | Example | Sources | Severity | Status |
| --- | --- | --- | --- | --- | --- |
| <a id="ec-10"></a>EC-10 | The materials argue for one market, but outreach pursues about fifteen. Who decides what to decline? | The Kpler draft pilot agreement takes 50% of the fee on signature for itemized household gas bills. No collection path for bills exists or is planned, so the advance becomes a promise we cannot keep. | *01 – The business we are building* ("would scatter the team"); *Kpler – Data Pilot Agreement* §2; partner packs and outreach memos | High | Needs more research |
| <a id="ec-11"></a>EC-11 | Repeat participation is a pilot success measure, but nothing can measure it. | "How many of last month's contributors came back?" cannot be answered from analytics, because each offer gets its own random ID. Erasures also shrink past cohort counts after the fact. | [analytics.md](analytics.md); [architecture.md](architecture.md); [product/overview.md](product/overview.md) | Medium | Needs more research |
| <a id="ec-13"></a>EC-13 | A shopper who switches to a competing store looks like one who stopped buying. | Of 20 shoppers who try a promoted cereal at Store A, 8 buy it next time at Store B. Store A never sees it, so they count as "didn't repeat". Results lean toward loyal shoppers. | *Consumer Strategy* p10; [square.ts](../packages/sources/square.ts) (`ignored.merchant`) | High | Needs more research |
| <a id="ec-14"></a>EC-14 | 30-day retention can delete the first observation before the follow-up arrives. | A promotion ends on day 21 and the next purchase comes on day 40. The first category was deleted on day 30, so there is no before/after pair. | [packages/contracts/demo.ts](../packages/contracts/demo.ts) (`retentionDays: 30`); *Consumer Strategy* p5 | Medium | Needs more research |
| <a id="ec-20"></a>EC-20 | The timing of a push alert can reveal where someone was. | A generic "New offer" alert arrives 90 seconds after checkout at a known pharmacy or liquor store. On a shared phone, the timing gives the visit away. | [privacy-security-register.md](privacy-security-register.md) OPEN-05 (copy only) | Low–medium | Needs more research |
| <a id="ec-23"></a>EC-23 | The offer names Molterra as recipient, but processors handle the data too. | *Inference:* an AIP research summary may send contribution rows to a hosted model. The founding materials say a remote model needs disclosure and permission. | [foundry/aip.md](foundry/aip.md); *How I would collect opt-in signals* p6; *Data exploitation* p6 | Medium | Needs more research |
| <a id="ec-25"></a>EC-25 | A withdrawal may not reach a buyer until the licence ends. | Under the Kpler draft, deletion happens at the end of the use period. Someone who withdraws in month 2 of a 12-month licence stays in the buyer's copy for 10 more months. | *Kpler – Data Pilot Agreement* §9; [privacy-security-register.md](privacy-security-register.md) OPEN-08; *Consumer exploitation* p7 | Medium–high | Needs more research |
