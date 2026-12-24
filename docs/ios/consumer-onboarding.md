# Molterra Data sign-up

Sign-up asks one question per screen, shows progress and has **Back** on every step. A sample offer can be read before signing up. Everything in this build is simulated and stays in memory on the phone: no account, sign-in, email, link or network call is made, and quitting the app clears every answer. Code: [OnboardingFlow.swift](../../ios/Consumer/OnboardingFlow.swift), rules and receipt in [Onboarding.swift](../../ios/Consumer/Study/Onboarding.swift).

This page records the rule each screen was built against. It is an engineering note, not legal advice; the items under [Open for counsel](#open-for-counsel) need a lawyer before real data or money is involved.

## Screens

| # | Screen | Captures | Rule behind it |
| --- | --- | --- | --- |
| 1 | Welcome: **Get started**, **Browse a sample offer** | Nothing | Apple 5.1.1(v): features that do not need an account work without one, so the offer terms are readable first. |
| 2 | Create account: Sign in with Apple or email, links to Terms and Privacy Policy | Sign-in method, email (demo) | Apple 5.1.1(i): the privacy policy is reachable in the app before any data is asked for. Apple 4.8: Sign in with Apple is offered beside email. |
| 3 | Email code (skipped for Apple) | Nothing kept | Confirms the address belongs to the person. The demo shows the code on screen and sends no email. |
| 4 | Legal name | First and last name | Needed to match a payout to a person. Apple 5.1.1(iii): ask only for data the feature needs. |
| 5 | Date of birth | Birth date if 18 or over | 18 and over only. An under-18 answer ends at a neutral screen, clears every earlier answer and keeps no birth date. The question does not hint at the cut-off before the answer. |
| 6 | Home state and ZIP, typed | State, 5-digit ZIP | United States only; the state decides which privacy law applies. Apple 5.1.1(iv): a typed address is always accepted in place of location. |
| 7 | Location: explanation, then the system When In Use prompt | Allowed, not allowed or skipped | Apple 5.1.1(iv), 5.1.5 and 5.1.2(i): explain the use first, never require location to use the app or earn a reward. **Not now** keeps the typed ZIP. |
| 8 | Notifications: explanation, then the system prompt | Allowed, not allowed or skipped | Apple 4.5.4 and 5.1.2(i): push is never required and is not used for advertising. **Not now** says offers wait in the inbox. |
| 9 | Your data picture: six life areas | For each area: on or off, time of consent, chosen connect route; for AI assistants, which ones the person uses | Apple 5.1.1(ii) and 5.1.2(i): separate consent per use. Each card starts off and shows what is collected, how, recipient, purpose, retention and the simulated reward. **Turn on** and **Not now** have equal weight (Maryland 14-4707 and CCPA rules on consent bar designs that steer the answer). |
| 10 | Privacy choices: three unticked boxes | Reward program, precise location, analytics | CCPA 1798.125(b)(3): a financial incentive needs opt-in consent given after a clear description of its terms, revocable at any time, so it is its own box and not part of the Terms. CCPA treats precise geolocation as sensitive personal information and Maryland 14-4707 limits sensitive data to what is strictly necessary, so it has its own box. Analytics is optional and never affects rewards. |
| 11 | Review: consent receipt, then the app | Time of finishing | The person sees every answer and choice before it takes effect and can go back to change it. |

After sign-up, **Privacy** shows the receipt, lets the person change life areas and privacy choices, and has **Delete my account and answers**, which clears everything and returns to Welcome (Apple 5.1.1(v): account deletion inside the app).

## Life areas

| Area | Route | Described as collected |
| --- | --- | --- |
| Purchases and receipts | Receipt forwarding address | Purchase category |
| Rides and travel | Forwarded receipts from Uber and similar services | Trip category |
| AI assistants (ChatGPT, Claude, Gemini, Muse, other) | Safari extension on AI sites, or Molterra's own AI chat | Topic category of a chat the person chooses |
| Location and places | Location while the app is open | Place category |
| Subscriptions and bills | Card or bank link | Subscription category |
| Partner merchants | The existing sample source | Purchase category |

Turning an area on records the choice only. No route is built, nothing is collected, and the stored-field rule in [AGENTS.md](../../AGENTS.md) is unchanged: `purchase_category` is still the only field an accepted offer may store. The category wording on the cards is a placeholder for the product and legal owners to settle before any area goes live. Health data is excluded: there is no HealthKit or WHOOP area.

The completeness figure counts areas that are on ("2 of 6 areas on"). It carries no target, streak or warning.

## What changed in the build checks

- The app now carries `NSLocationWhenInUseUsageDescription`, needed for the system location prompt. [check-consumer-archive.py](../../ios/check-consumer-archive.py) allows that one key, requires its text to mention the ZIP fallback and still rejects every other `*UsageDescription` key.
- The privacy manifest is still empty and the check still requires that. Apple's manifest lists data that leaves the device; this build sends nothing, reads no location and uses no required-reason API. It must change in the same pull request that first transmits any sign-up answer.
- Notifications use the local authorization request only. There is no push entitlement and no remote registration.

## Follow-ups, not built

- **Age category for app stores.** Texas SB 2420 and Utah 13-76-202 put age-category duties on apps. Apple's Declared Age Range API is the intended way to receive the age category; the typed birth date here does not satisfy those laws on its own.
- Real Sign in with Apple, a real emailed code, a server account, persistence across launches and server-side deletion.
- Real connect routes for each life area.
- Gating simulated credit on the reward-program box. The sample offer in the app still credits $0.25 whether or not the box is ticked.

## Open for counsel

- **COPPA.** Whether a neutral age screen plus keeping nothing is enough, and whether a repeat attempt in the same session or after relaunch must be blocked.
- **Other states' location rules.** Opt-in and notice duties for precise location outside California and Maryland.
- **Tax forms for real payouts.** What identity and tax information must be collected, and when.
- **Apple 5.1.2(i).** Its limit on sharing data collected in the app with third parties, and how that bounds who may receive consented data.
- The Terms, Privacy Policy and notice of financial incentive shown in the app are demo text.
