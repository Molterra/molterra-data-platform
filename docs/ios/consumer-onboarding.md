# Molterra Data sign-up

Sign-up starts on one screen with three ways in, then asks one question per screen with a progress bar and **Back** on every step. Everything in this build is simulated and stays in memory on the phone: no account, sign-in, email, link or network call is made, and quitting the app clears every answer. Code: [OnboardingFlow.swift](../../ios/Consumer/OnboardingFlow.swift), artwork in [Art.swift](../../ios/Consumer/Art.swift), rules and receipt in [Onboarding.swift](../../ios/Consumer/Study/Onboarding.swift).

This page records the rule each screen was built against. It is an engineering note, not legal advice; the items under [Open for counsel](#open-for-counsel) need a lawyer before real data or money is involved.

## Screens

| # | Screen | Captures | Rule behind it |
| --- | --- | --- | --- |
| 1 | Start: **Continue with Apple**, **Continue with Google**, **Continue with email**, links to Terms and Privacy Policy | Sign-in method (demo) | Apple 5.1.1(v): features that do not need an account work without one, so the offer terms are readable first. Apple 5.1.1(i): the privacy policy is reachable before any data is asked for. Apple 4.8: Sign in with Apple is offered with equal weight beside Google and email. No keyboard opens until email is chosen. |
| 2 | Email (email only) | Email (demo) | Asked only when the person chose email. |
| 3 | Email code (email only) | Nothing kept | Confirms the address belongs to the person. The demo shows the code on screen and sends no email. Apple and Google skip screens 2 and 3. |
| 4 | Legal name | First and last name | Needed to match a payout to a person. Apple 5.1.1(iii): ask only for data the feature needs. |
| 5 | Date of birth | Birth date if 18 or over | 18 and over only. An under-18 answer ends at a neutral screen, clears every earlier answer and keeps no birth date. The question does not hint at the cut-off before the answer. |
| 6 | Home state and ZIP, typed | State, 5-digit ZIP | United States only; the state decides which privacy law applies. Apple 5.1.1(iv): a typed address is always accepted in place of location. |
| 7 | Location: explanation, then the system When In Use prompt | Allowed, not allowed or skipped | Apple 5.1.1(iv), 5.1.5 and 5.1.2(i): explain the use first, never require location to use the app or earn a reward. **Not now** keeps the typed ZIP. |
| 8 | Notifications: explanation, then the system prompt | Allowed, not allowed or skipped | Apple 4.5.4 and 5.1.2(i): push is never required and is not used for advertising. **Not now** says offers wait in the inbox. |
| 9 | Choose what to share: six life areas | For each area: on or off, time of consent, chosen connect route; for AI assistants, which ones the person uses | Apple 5.1.1(ii) and 5.1.2(i): separate consent per use. Each tile starts off and opens its own sheet showing what is collected, how, recipient, purpose, retention and the simulated reward. Choices in the sheet are staged: **Confirm** applies them, **Cancel** or swiping the sheet away changes nothing. **Share this area** and **Not now** have equal weight (Maryland 14-4707 and CCPA rules on consent bar designs that steer the answer). |
| 10 | Privacy choices: three switches, all off | Reward program, precise location, analytics | CCPA 1798.125(b)(3): a financial incentive needs opt-in consent given after a clear description of its terms, revocable at any time, so it is its own box and not part of the Terms. CCPA treats precise geolocation as sensitive personal information and Maryland 14-4707 limits sensitive data to what is strictly necessary, so it has its own box. Analytics is optional and never affects rewards. |
| 11 | Review: consent receipt grouped by section with **Edit**, a summary screen, then the app | Time of finishing | The person sees every answer and choice before it takes effect and can go back to change it. |

After sign-up, **Privacy** shows the receipt, lets the person change life areas and privacy choices, and has **Delete my account and answers**, which clears everything and returns to the start screen (Apple 5.1.1(v): account deletion inside the app).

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

The chooser states how many areas are on ("2 areas on"). It carries no total, target, streak or warning.

## Artwork and brand marks

Every picture is drawn in SwiftUI in [Art.swift](../../ios/Consumer/Art.swift) or is a bundled image in `ios/Consumer/Studies.xcassets`. The app requests nothing at run time and holds no Logo.dev token.

| Asset | Source | Fetched |
| --- | --- | --- |
| `brand-chatgpt` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/chatgpt.com` | 2026-12-24 |
| `brand-claude` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/claude.ai` | 2026-12-24 |
| `brand-gemini` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/gemini.google.com` | 2026-12-24 |
| `brand-muse` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/muse.ai` | 2026-12-24 |
| `brand-uber` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/uber.com` | 2026-12-24 |
| `brand-lyft` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/lyft.com` | 2026-12-24 |
| `brand-amazon` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/amazon.com` | 2026-12-24 |
| `brand-doordash` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/doordash.com` | 2026-12-24 |
| `brand-instacart` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/instacart.com` | 2026-12-24 |
| `brand-spotify` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/spotify.com` | 2026-12-24 |
| `brand-netflix` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/netflix.com` | 2026-12-24 |
| `brand-airbnb` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/airbnb.com` | 2026-12-24 |
| `brand-walmart` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/walmart.com` | 2026-12-24 |
| `brand-target` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/target.com` | 2026-12-24 |
| `brand-starbucks` | Logo.dev free download, "Logo", from `https://www.logo.dev/search/brands/starbucks.com` | 2026-12-24 |
| `google-g` | Google's sign-in branding package, `https://developers.google.com/static/identity/images/signin-assets.zip` (the G from the iOS button artwork). Logo.dev's Google page offered no individual download. | 2026-12-24 |
| Apple logo | The system `apple.logo` symbol, as Apple's Sign in with Apple guidelines allow. | n/a |
| Molterra mark | `MolterraMark` in `ios/Molterra/Assets.xcassets`, already in the repo. | n/a |

Each file was downloaded by hand through the page's own download dialog and checked by eye against the product's current mark. The marks identify the services a person may choose to share from; they do not imply a partnership, and their use needs sign-off from the brand owners' guidelines before a public release.

## What changed in the build checks

- The app now carries `NSLocationWhenInUseUsageDescription`, needed for the system location prompt. [check-consumer-archive.py](../../ios/check-consumer-archive.py) allows that one key, requires its text to mention the ZIP fallback and still rejects every other `*UsageDescription` key.
- The privacy manifest is still empty and the check still requires that. Apple's manifest lists data that leaves the device; this build sends nothing, reads no location and uses no required-reason API. It must change in the same pull request that first transmits any sign-up answer.
- Notifications use the local authorization request only. There is no push entitlement and no remote registration.

## Follow-ups, not built

- **Age category for app stores.** Texas SB 2420 and Utah 13-76-202 put age-category duties on apps. Apple's Declared Age Range API is the intended way to receive the age category; the typed birth date here does not satisfy those laws on its own.
- Real Sign in with Apple, real Google sign-in, a real emailed code, a server account, persistence across launches and server-side deletion.
- Real connect routes for each life area.
- Gating simulated credit on the reward-program box. The sample offer in the app still credits $0.25 whether or not the box is ticked.

## Open for counsel

- **COPPA.** Whether a neutral age screen plus keeping nothing is enough, and whether a repeat attempt in the same session or after relaunch must be blocked.
- **Other states' location rules.** Opt-in and notice duties for precise location outside California and Maryland.
- **Tax forms for real payouts.** What identity and tax information must be collected, and when.
- **Apple 5.1.2(i).** Its limit on sharing data collected in the app with third parties, and how that bounds who may receive consented data.
- The Terms, Privacy Policy and notice of financial incentive shown in the app are demo text.
