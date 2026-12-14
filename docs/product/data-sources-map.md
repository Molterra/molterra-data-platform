# Data sources and incentives map

What do we need to know about a person's decisions? How could we capture each piece, and what do Apple's rules and each source's own terms allow us to do with it? This map answers those questions for every source and incentive under discussion. It is the reference for deciding what can feed buyer studies ("stories") and what can only power a private feature for the participant.

Status: research for discussion, December 2026. Nothing beyond the Square pilot is built. This is our reading of public terms, not legal advice. Terms change, so check the live text before building. Related: [ios-sources.md](../ios-sources.md), [incentives.md](incentives.md), [edge-cases.md](../edge-cases.md).

## The gate before anything reaches a buyer

Apple's App Review Guideline 5.1.2(i) says data collected from apps "may only be shared with third parties to improve the app or serve advertising", and 5.1.2(ii) bars repurposing data without further consent. That limits *every* route below that runs through our iPhone app, including receipts the participant hands over. Whether consented, aggregated studies for a named buyer can fit within 5.1.2 is the first question for Apple or counsel. [ios-sources.md](../ios-sources.md) already flags this. Until it is answered, "Yes" for buyer studies in this map means "yes, subject to 5.1.2".

A second constraint is our own product rule ([AGENTS.md](../../AGENTS.md)): sources filter before Molterra receives anything, and only consented fields (today `purchase_category`) are stored, with no amounts or merchant names. Routes that would send whole receipts, emails or amounts to our servers need a privacy decision first ([incentives.md](incentives.md) says the same for amounts).

## The two products and the wall between them

| | Buyer studies ("stories") | Private self-help features |
| --- | --- | --- |
| Who sees the data | Molterra and, with fresh consent, a named buyer, as aggregates | The participant only |
| What may feed it | Data the participant hands over directly, plus partner data we have rights to | Almost anything the participant links, within each source's terms |
| Examples | Receipts, forwarded email receipts, order exports, self-reported reasons | Sleep, workouts, Screen Time, quit-smoking or gym goals |

Data in the right-hand column never crosses into the left. That includes anything derived from it, such as "poor sleeper" or "trying to quit smoking". WHOOP ("based on or derived from"), Oura ("all data derived") and Strava's API Policy say their restrictions cover derived data; Apple's guidelines don't use the word, so applying it to HealthKit is our reading. Washington's My Health My Data Act requires a separate signed authorization to sell consumer health data, and it also covers health information inferred from other data. So health-revealing purchases on the left side (pharmacy items, nicotine replacement, pregnancy tests) need filtering too. *(Inference on MHMDA scope; counsel to confirm.)*

## How each capture method works

| Method | What it is | Who acts | Feeds studies? |
| --- | --- | --- | --- |
| Partner API | A merchant or platform sends data server to server (Square webhook, Plaid) | The partner, after the participant links | Only with a partner agreement that allows it |
| On-device framework | The app reads Apple data on the phone (HealthKit, Screen Time, Wallet via FinanceKit) | The app, with the participant's permission | No: Apple restricts third-party use |
| Wearable API | WHOOP, Oura and Strava send data server to server after the participant connects (OAuth) | The participant connects; the provider sends | No: each bans sale and restricts AI use |
| Shortcuts automation | A user-configured trigger (Wallet tap, notification, screenshot, email, arrive) passes data to a Molterra App Intent. In iOS 27 an iCloud link can carry the automation trigger (one-tap install untested). | The participant | Unclear for Apple Pay data; yes for content the participant chooses, such as a receipt screenshot |
| Screenshot or photo | The participant shares an image; the app reads it on the phone and sends only the approved field | The participant | Yes, subject to 5.1.2, with consent and trust labels |
| Data export | The participant downloads their own data (Amazon "Request your data", Uber, Spotify); the app parses it on the phone and sends only selected fields | The participant | Likely yes, subject to 5.1.2, as their own record *(our reading)* |
| Forwarding | The participant forwards receipt emails to a Molterra address | The participant | Needs a privacy decision: the whole email reaches our server before any filtering. Avoids Gmail API rules |
| Human entry | Typed or spoken answers, journal prompts, AI chat | The participant | Reasons yes, labelled as self-reported; health-related entries stay private |

## Data needs

| Need | What it tells us | Capture methods | Apple's rules | Source's own terms | Buyer studies | Private feature |
| --- | --- | --- | --- | --- | --- | --- |
| Receipts (in store and online) | Category today; items, brand and price only after a privacy decision | Photo, screenshot, share sheet; iOS 27 screenshot trigger; on-device text recognition | 5.1.1 disclosure; 5.1.2(i) limits sharing with third parties; 5.1.2(ii) no repurposing without consent | None; the participant owns the document | Yes, subject to 5.1.2, with consent for the buyer and trust labels. Filter health-revealing items | Yes |
| Email receipts | Online orders, deliveries, subscriptions | Forward to a Molterra address (needs a privacy decision); Shortcuts email trigger by sender (does it pass the body? test) | As above | Gmail API data cannot be sold, including derived data, so we avoid the API | Likely, subject to 5.1.2 and the forwarding decision | Yes |
| Online order history | Months of past orders at one retailer | Participant downloads their own export (for example Amazon "Request your data"); parsed on the phone, chosen rows only | As above | Retailer terms govern account use; the export is the participant's copy *(our reading)* | Likely, subject to 5.1.2; good for historical depth ([EC-01](../edge-cases.md#ec-01)) | Yes |
| Apple Pay taps | Merchant, amount, card, time | Shortcuts Wallet trigger passes merchant, amount, card and name; reportedly in-store taps only (test) | §5.1.2(vii) limits sharing data acquired via Apple Pay; does it cover a user's own automation? Ask Apple or counsel. FinanceKit needs an entitlement | Card issuer terms not engaged | Unclear. At most a category the participant approves; amount stays on the phone | Yes: "you just spent at…" reminders |
| Bank and card feeds | That money moved: amount, date, merchant | Plaid; FinanceKit | FinanceKit needs approval as a financial-management app | Plaid bans selling or renting user data "to marketers or any other third party" and requires disclosure of any anonymized-data use | No. Verification only | Yes: spending summaries |
| Purchase notifications | Orders, deliveries and spend alerts from other apps | iOS 27 notification trigger, filtered by app and keywords | User-configured; disclose what we receive | The sending app's terms do not reach the participant's own phone *(our reading)* | Unclear until tested: is the notification text passed on? Limit to shopping and bank apps | Yes |
| Merchant events | A purchase happened, signed by the merchant | Square webhook (current pilot) | n/a | Square developer terms plus a merchant agreement | Yes, with a merchant agreement | Yes |
| Sleep | Duration, timing, recovery | HealthKit; WHOOP API; Oura API; or a screenshot of the wearable's app | §5.1.3: no use or disclosure to third parties except health research with permission | WHOOP (Oct 2026): no sale even with consent, no AI training or development, no permanent copies beyond cache headers. Oura (June 2026) §4(d): no input to any AI model except through Oura's MCP Server; §4(c) applies even with consent; §6(f) delete within 72 hours of a request | No | Yes, without AI. WHOOP history can't be stored permanently. A screenshot avoids the API terms but not the wall |
| Activity and workouts | Gym visits, steps, training load | HealthKit; WHOOP, Oura, Strava APIs; Shortcuts "Find Health Samples" | §5.1.3 | Strava API Policy (June 2026) §5.3, §5.16: no AI use, even in a context window; no intermediaries or aggregators. WHOOP and Oura as above | No | Yes; no AI on WHOOP, Oura or Strava data |
| Screen Time | App and website use | Screen Time API (DeviceActivity, Family Controls) | Usage data stays inside a sandboxed report extension: no network access, not even our own app can read it. Family Controls needs Apple's distribution entitlement. §4.10 bars monetizing built-in capabilities such as Screen Time, so no rewards tied to it | n/a | No | Only displayed inside the extension; app limits as a goal tool. A participant's screenshot of their summary is possible, but stays private |
| Location | Store visits, routines | Core Location; Shortcuts arrive trigger | Sharing location with brokers counts as tracking; precise location is sensitive under state laws | n/a | No. At most a region the participant states | Yes: "snap your receipt" reminders on arrival |
| Reasons and context | Why they chose, what else they considered | In-app prompts, typed or voice; on-device speech recognition | Disclose any third-party AI and get explicit permission before sending data to it (§5.1.2(i)) | AI provider terms; retention and training settings | Yes, labelled as self-reported, kept apart from inferences ([EC-03](../edge-cases.md#ec-03)) | Yes |
| Moments for journaling | Workouts, places, photos, people the participant chooses | Apple Journaling Suggestions API (iOS 17.2+, needs Apple's journaling entitlement); the participant picks moments | Suggestions are made on the phone; the app only receives what the participant chooses | n/a | No by default. Moments draw on workouts, places, contacts, media and logged moods | Yes |

### Which sources can feed stories, and how

| Route | Sources | Into buyer studies? |
| --- | --- | --- |
| Partner API | Merchant events (Square), merchant order APIs | Yes, with a partner agreement |
| Partner API, verification only | Plaid, FinanceKit | No. Use only to check a participant's own receipts |
| Platform or wearable API | HealthKit, WHOOP, Oura, Strava, Screen Time, Gmail | No |
| Participant hands it over | Receipts, screenshots, data exports, typed or spoken reasons (forwarded emails after a privacy decision) | Yes, subject to 5.1.2, with consent for the buyer and purpose |
| Shortcuts | Screenshot trigger (receipts): yes. Wallet trigger and notification trigger: unclear | Decide after Apple's answer and device testing |

## Incentives

| Incentive | How it works | Data it uses | Capture | Apple and source terms | Effect on the data | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| Habit mirror | "You bought coffee 4 times this month, 3 of them store brand" | Categories already shared | In-app | Fine | Medium: seeing habits changes them | Build first; measure |
| Study readouts | "Your answers helped a brand decide…" | None new | In-app | Fine | Low | Build first |
| Streaks | Weekly check-in streak | Check-ins, including "nothing bought" | In-app, widget, Control Center, Siri (App Shortcuts) | Fine; never require notifications for rewards | Medium; only safe on reporting ([EC-26](../edge-cases.md#ec-26)) | Only on reporting |
| Social | "Households like yours…"; group challenges | Aggregates | In-app | Fine if anonymous | Medium; friend feeds create referral clusters ([EC-04](../edge-cases.md#ec-04)) | Anonymous groups only |
| Self-help goals: gym | "Get to the gym 3 times a week" | Workouts | HealthKit on the phone, or WHOOP via its API | §5.1.3 and WHOOP terms: private use only, no AI | High if mixed with studies | Private feature; goal-setters kept out of frequency studies or reported separately, as in incentives.md |
| Self-help goals: quit smoking | Daily "did you smoke today?" plus cravings | Self-report; health-related | Manual or voice | Consumer health data; Washington needs a signed authorization to sell | High | Private feature only |
| Self-help goals: screen use | "Under 2 hours of social media" | Screen Time | Family Controls limits; report inside the extension | Data cannot leave the extension | Low for studies, since nothing leaves | Private feature; needs Apple's entitlement |
| Weekly journal prompts | "How did the week go? What got in the way of your goal?" | Free text or voice | Typed, on-device dictation, or an AI chat companion (like Mindsera or Ask Lila) | Disclose any hosted AI (§5.1.2(i)); prefer on-device models; WHOOP, Oura and Strava data must not feed a hosted AI | Purchase reasons can feed studies with consent; health content stays private | Build as private; offer opt-in to share purchase reasons |
| Data dividend | Share of revenue when your data is used | Study participation | n/a | California financial-incentive notice (OPEN-07) | Low to medium; still rewards volume | Consider |
| Sweepstakes | Entries for prizes | n/a | n/a | §5.3: developer-sponsored, official rules saying Apple isn't involved; US sweepstakes law needs a free way to enter | High | Avoid |
| Merchant perks | Discounts at the enrolled store | n/a | n/a | Merchant agreement | High: inflates the merchant | Avoid |

## Recommended order

0. **Ask Apple or counsel** whether consented, aggregated buyer studies fit App Review 5.1.2(i) and (ii). Everything below depends on it.
1. **Studies:** receipts by screenshot or photo and order exports, parsed on the phone so only approved fields leave it, with trust labels. Forwarded emails after a privacy decision.
2. **Retention:** the habit mirror, study readouts and reporting streaks, with App Shortcuts for one-tap check-ins.
3. **Private coach:** gym, sleep, screen-use and quit-smoking goals, with weekly journal prompts. Keep it on the phone where possible and walled off from studies.
4. **Experiments:** iOS 27 one-tap automations (Wallet, notification, screenshot) on test devices, plus a written question to Apple about §5.1.2(vii).

## Open questions

- Can consented, aggregated studies for a named buyer fit within App Review 5.1.2(i) and (ii)?
- Does Apple treat Wallet-trigger data from a participant's own automation as "data acquired via Apple Pay"?
- Does the iOS 27 notification trigger pass the notification's text to the shortcut, or only use it to filter?
- Does an iOS 27 iCloud link install a Wallet automation in one step, or does the participant still pick cards?
- Is a participant's own retailer data export free of the retailer's terms for research use?
- Which journal topics and purchase categories count as consumer health data under Washington's and Nevada's laws?
- Does the Shortcuts email trigger pass the email body, or only fire? Is the Wallet trigger really in-store only?
- Should receipt forwarding stay on the list, given it sends whole emails to our server?
- The "Lana AI" journaling app could not be found; similar apps are listed above.

## Sources

- Apple: [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) · [User privacy and data use](https://developer.apple.com/app-store/user-privacy-and-data-use/) · [DeviceActivityReport](https://developer.apple.com/documentation/deviceactivity/deviceactivityreport) · [Screen Time data stays in the extension (forum)](https://developer.apple.com/forums/thread/817516) · [Journaling Suggestions and privacy](https://www.apple.com/legal/privacy/data/en/journaling-suggestions/) · [App Intents](https://developer.apple.com/documentation/appintents/app-intents) · [What's new in Shortcuts, WWDC26](https://developer.apple.com/videos/play/wwdc2026/310/) · [What's new in iOS 27](https://support.apple.com/en-ph/149045)
- Shortcuts in practice: [Transaction trigger fields](https://www.idropnews.com/ios-17/this-new-ios-17-shortcut-will-help-you-keep-track-of-your-spending/197589/) · [Automations in iCloud links](https://www.derekseaman.com/2026/07/perfect-shortcut-focus-mode-tracking-for-ios-27-and-ipados-27.html) · [Notification trigger guide](https://wiki.beard.fm/how-tos/how-to-create-automations-that-trigger-from-app-notification) · [In-store taps only](https://cccsso.github.io/travel-sort-expense-landing-page/automation-help)
- Sources' terms: [Plaid Developer Policy](https://plaid.com/developer-policy/) · [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy) · [WHOOP API Terms](https://developer.whoop.com/api-terms-of-use/) · [Oura API and MCP Agreement](https://cloud.ouraring.com/legal/api-agreement) · [Strava API Agreement](https://www.strava.com/api-agreement) · [Strava API Policy](https://www.strava.com/legal/api_policy)
- Exports and journaling: [Amazon: request your data](https://www.amazon.com/gp/help/customer/display.html?nodeId=TP1zlemejtTn6pwYKS) · [Mindsera](https://www.mindsera.com/) · [Ask Lila](https://apps.apple.com/us/app/-/id6753980372)
