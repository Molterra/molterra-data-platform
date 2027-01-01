# Molterra Data sign-up

Sign-up starts on one screen with three ways in, then asks one question per screen with a progress bar and **Back** on every step. Sign-in and optional profile saving require the consumer API. Shopping chat supports a consented category in the connected pilot. The sample checkout and credits are simulations. Code: [OnboardingFlow.swift](../../ios/Consumer/OnboardingFlow.swift), artwork in [Art.swift](../../ios/Consumer/Art.swift), rules and receipt in [Onboarding.swift](../../ios/Consumer/Study/Onboarding.swift).

This page records the rule each screen was built against. It is an engineering note, not legal advice; the items under [Open for counsel](#open-for-counsel) need a lawyer before real data or money is involved.

## Before sign-in

The black Molterra logo settles into focus on ivory and dissolves before the sign-in page fades in. The logo sequence lasts about 2.5 seconds. A tap skips it. Reduce Motion, VoiceOver and the `--still` test argument skip it automatically. Returning to sign-in within a session does not replay it.

The start page shows **Earn on your terms** below six illustrative $1 offers that rotate every 3.5 seconds. Tap to advance. Automatic changes pause while a sheet is open, sign-in is busy or the app is inactive. Reduce Motion, VoiceOver and the `--still` test argument also pause rotation. These are artwork examples only. After setup, a participant can choose a screenshot or receipt for local review. The sample study still credits $0.25 in simulated USD.

Open **Privacy Policy** to compare the three methods under **How sign-in works** without starting sign-in. **Done** or swiping down returns to the same page. Both builds explain account separation, retention after leaving setup and where to delete a connected account. The offline demo identifies itself in the sheet. It creates no account and sends no email.

In a connected build, [Apple](https://developer.apple.com/documentation/signinwithapple/authenticating-users-with-sign-in-with-apple) verifies the account without a request for contact details. Google Sign-In uses its standard profile and email scopes. The app requests no [additional Google API access](https://developers.google.com/identity/sign-in/ios/api-access). Email sign-in uses Resend for code delivery. Each method identifies a separate account. Sign-in alone never saves setup answers, links an activity source or approves a study offer.

## Connected setup (synthetic tests only)

This branch integrates the [native account service](../consumer-api.md#apple-google-and-email-code-sign-in) and checkout routes. Configure native sign-in and the matching deletion role. Do not deploy this against real users yet. No Core account, workspace, session or keys are used.

- Set `CONSUMER_API_ORIGIN` to the HTTPS consumer origin at build time. Unconfigured builds report an error, never an automatic demo login. For Debug in Simulator only, `--local-consumer` selects `http://127.0.0.1:4319`. `--offline-study` instead selects the original in-memory UI fixture (no network, demo code). Neither option enables a Release bypass.
- Enable Sign in with Apple on the consumer identifier, refresh signing profiles and set the server audience to `co.molterra.consumer`. Apple supplies an identity token through AuthenticationServices; no contact scopes are requested.
- Configure a Google iOS OAuth client for that same bundle. Set `CONSUMER_GOOGLE_CLIENT_ID` and `CONSUMER_GOOGLE_SCHEME` (the dot-separated components of the client ID in reverse order). The official Google Sign-In SDK presents the flow and receives the callback. Only the ID token goes to the consumer API. No provider secrets or Foundry tokens belong on the phone.
- A sign-in creates a pseudonymous account, including when setup is abandoned. The optional **Stay signed in** switch stores the consumer session for a saved profile in [device-only Keychain](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly). On a cold launch the app revalidates the session with the same service before opening the account, folder and history. Server expiry is 30 days after native sign-in. Switching the preference off clears the saved token. Providers are separate accounts. Sign out revokes the active session. Deletion uses the authenticated account endpoint and returns to the start only after success. The server retains accounting records separately.
- On **Review**, read the API's `account-v1` notice and choose **Save setup to my account** or **Continue without saving**. Only explicit save transmits legal name, birth date, state, ZIP, selected area keys and reward, location and analytics choices. Storage is for eligibility and restoring setup until deletion, with no research grant or reward. Subsequent Privacy edits to saved choices commit on Done. Device prompts, assistant names, messages and pictures stay local. Neither sign-in nor saving publishes a Foundry event.

## Screens

| # | Screen | Captures | Rule behind it |
| --- | --- | --- | --- |
| 1 | Start with Apple, Google or email. Review sign-in details, Terms and Privacy Policy first. | Reading the sheets submits nothing. Apple or Google sign-in exchanges an ID token for a session. | The privacy policy is reachable before sign-in. Apple, Google and email have equal prominence. No keyboard opens until email is chosen. |
| 2 | Email (email only) | Address sent to the API and Resend | Asked only when the person chose email. |
| 3 | Email code (email only) | Nothing kept | Confirms the address belongs to the person. Only the Debug offline fixture shows a code on screen. Apple and Google skip screens 2 and 3. |
| 4 | Legal name | First and last name | Needed to match a payout to a person. Apple 5.1.1(iii): ask only for data the feature needs. |
| 5 | Date of birth | Birth date if 18 or over | 18 and over only. An under-18 answer ends at a neutral screen, clears every earlier answer and keeps no birth date. The existing sign-in record is separate and can be removed on this screen. |
| 6 | Home state and ZIP, typed | State, 5-digit ZIP | United States only; the state decides which privacy law applies. Apple 5.1.1(iv): a typed address is always accepted in place of location. |
| 7 | Connections | Store, receipt folder, AI reminders, automatic receipt reminders, Shortcuts and optional favorites | Continue with no selections. Each feature requests only the permissions it needs. Store pairing and local reminders take effect when confirmed, independently of profile saving. |
| 8 | Privacy choices | Reward program, analytics | Both are optional and off by default. An existing account can also clear its old location preference. Receipt reminders use a separate, device-only opt-in in Connections. |
| 9 | Review with **Edit** | Optional setup storage and session restoration | Save or continue directly into Services. The offline demo includes a summary. |

After sign-up, **Privacy** shows the receipt, lets the person change life areas and privacy choices, and has **Delete my account and answers**, which removes saved setup and contributions while retaining accounting evidence and returns to the start screen (Apple 5.1.1(v): account deletion inside the app).

## AI check-ins

Open **[Services](consumer-home.md) → AI check-ins**. The same screen is under **Connections → AI check-ins** and in Privacy. With a saved profile, **Add shortcut** directly from Services or Privacy saves only the additional area key with the existing setup. In the Connect editor, Done still commits the draft. Without a saved profile the shortcut stays local. Choose **Turn on reminders** to allow a generic local alert on this phone. Notification permission alone never enables the action. **Send a test reminder** exercises delivery. Open **Inbox → AI check-in** with or without alerts.

For reminders that prefill a source, follow [Set up a reminder on iPhone](shortcut-rules.md). **Remind Me After** accepts a single label, including iOS 27 notification rules. **Ask on this iPhone** offers a separate shopping question on devices with an available Apple on-device model. “Answer received in Molterra” appears only for those responses. Other assistant sources show “Reported by you.” The generic **AI Check-In** action below remains available.

| When | Setup | Meaning |
| --- | --- | --- |
| After a question asked through a shortcut | In Shortcuts, put **AI Check-In** immediately after the assistant action. For example, on a supported iPhone use [Use Model with ChatGPT](https://support.apple.com/guide/iphone/iph78c41eaf8/ios), then **AI Check-In**. Select the model response explicitly for any subsequent Show Content action. | The shortcut reached this step. The action takes no text or attachments and does not know whether the model answered correctly. |
| After talking to Siri | Say “Siri, check in with Molterra Data.” | Explicitly runs the [App Shortcut](https://developer.apple.com/documentation/appintents/acceleratingappinteractionswithappintents). Other Siri requests are invisible to the app. |
| After leaving ChatGPT, Gemini, Claude or another installed app | In Shortcuts create an [App automation](https://support.apple.com/en-euro/guide/shortcuts/apde31e9638b/9.0/ios/26), choose the app, **Is Closed** and **Run Immediately**. Add **AI Check-In**. | A switch away from the app is sufficient. A reminder does not establish that a question was asked. The automation belongs to the device owner. |

The [iOS sandbox](https://support.apple.com/guide/security/security-of-runtime-process-sec15bfe098e/web) keeps other apps' activity private. Choosing a logo shows setup instructions. It grants no account access. The [action](../../ios/Consumer/AssistantReminders.swift) requests a [local notification](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app) immediately when both settings allow it. Focus and notification settings affect delivery. It coalesces alerts using one identifier and suppresses repeats within 30 minutes while a recent notification remains visible or the process remembers its last submission. The explicit test bypasses this interval.

Tapping a generic AI Check-In opens the category question after setup. Dismissal sends nothing. **Count my question only** increments a visible session total and grants no credit. Choosing to share a purchase category also counts one question after a successful decision. Clear the count from AI check-ins. It disappears on quit, sign-out, reset or deletion. No assistant name, prompt, response, app-use event, timestamp or count enters the participant database, analytics or Foundry. Only the existing approved purchase category and its consent metadata may reach the worker. A prompt itself has no payout. The separate [pilot rules](../ios-sources.md) keep all credits simulated.

The AI reminder preference is separate from purchase alerts. Turning it off removes the local alert. Sign-out, account deletion or demo reset also turns it off. Remove any personal automation separately in Shortcuts. Physical release checks must cover Siri invocation by name, model-action chaining, app switching without asking a question, repeat suppression, locked and unlocked delivery, denied permission, Focus, cold launch, and deletion while a reminder is visible.

## Sources and shopping chat

**Services → Connect** returns to the same setup used during onboarding. When a signed-in shopper pairs a store while Inbox is open, the active Inbox starts checking for new offers every 30 seconds. Switching tabs, leaving the app or disconnecting stops that timer.

- **Receipt folder** opens Files. On a signed-in account with a local history scope, this iPhone stores one encrypted [directory bookmark](https://developer.apple.com/documentation/uikit/providing-access-to-directories). A future sign-in to the same account can reopen the folder. Stale access requires reselection. Disconnect to forget the bookmark. The demo uses session access only. Choose a dedicated folder on this iPhone or a supported file provider. When the app returns to the foreground or the user opens Inbox, the app checks that folder again. Manual refresh is available. No background mailbox access or vendor login is involved.
- A scan reads supported top-level PDF, TXT, HEIC, JPEG and PNG files up to 8 MiB each. It reads the first PDF page and shows at most 20 unreviewed receipts per scan. File names and scan suggestions are local to this session. Saving a private entry can retain a local file fingerprint for up to 30 days. Choosing another folder, disconnecting, quitting or signing out clears the list. Files still in a connected folder can appear again.
- **Store account** uses the [participating checkout](../square-intake.md#pair-a-shopper) and appears when the signed-in service enables enrollment. Scan a private QR on a supported device or use the system Paste button to link a pass. If configured, enable optional checkout alerts before pairing. Denying alerts keeps the Inbox connection. The account restores the link separately from setup preferences. Disconnecting stops new checkouts. Earlier offers remain reviewable until expiry. The phone sends no approval on pairing.
- **Shopping chat** works without a folder or a store. The separate **Sample checkout** runs locally.

Test system picker permissions, changing folders and the [camera availability fallback](https://developer.apple.com/documentation/visionkit/datascannerviewcontroller/isavailable) on a physical iPhone. Use a private synthetic shopper, sandbox QR and signed fixture before enabling a partner.

[Sources.swift](../../ios/Consumer/Sources.swift) shows three bundled examples for each of online orders, rides, AI assistants, local purchases, subscriptions and in-store shopping. **Add all** and the individual plus buttons change which shortcuts appear in Services. Review saves the six existing area keys with the optional profile. A profile saved previously can be updated from Privacy. Removing a shortcut removes no approved contributions. Shopping examples fill editable starters. AI logos select setup instructions. It never initiates third-party sign-in, pulls an account history or implies a merchant agreement.

[ShoppingSheet.swift](../../ios/Consumer/ShoppingSheet.swift) accepts a message or one user-selected picture. Vision reads a downsampled copy locally. [Shopping.swift](../../ios/Consumer/Study/Shopping.swift) suggests categories using whole words and phrases and asks for clarification when there is no single match. The participant can correct a suggestion or choose one of the four categories. No chat, receipt, merchant name, assistant name or OCR result is part of setup, analytics or a server request. Closing the sheet discards its conversation. A scan never echoes OCR text.

**Review category** requests a quote with no body. Only **Share … now** sends the chosen category. This approval is independent of saving setup. **Not now** dismisses the quote without deciding it. The receipt confirms the simulated credit. Connected History loads the participant’s credit ledger separately from the sample checkout. It displays no category values. The offline fixture simulates the steps in memory. An incompatible or unavailable service cannot silently become an offline approval.

### Connected test dependencies

Use synthetic accounts and data. This branch includes the native account API and the [transactional Foundry outbox](../../packages/foundry-sync/dispatch.ts). Migrate from the checkout branch with its original migration names. The shopping route is unavailable on a backend missing that support. Deploy and monitor the worker separately before enabling the study. The phone never addresses Foundry and does not claim downstream delivery when the API acknowledges an acceptance.

Verify that signing in and saving shortcuts create no Foundry event. Approve one category twice for the same quote and assert a single transfer and outbox upsert. Check the stream record has only opaque keys, consent metadata and the category. Delete the test account and verify the matching value-free tombstone. See [the endpoint contract](../consumer-api.md#shopping-chat).

## Automatic receipt reminders

Choose **Connect → Receipt reminders → Turn on automatic reminders** once on this phone. There is no store list to configure. iOS controls notification, Always and Precise Location authorization. It may ask for confirmation later. If access is limited, the sheet links to Settings. Disable in Connections or Privacy. A legacy location preference or one-shop reminder never enrolls anyone. If the account scope is unavailable at sign-in, pause until the same account can be verified. Signing out or switching accounts clears the opt-in. Inbox and manual review work without permissions.

The phone subscribes to [Core Location visits](https://developer.apple.com/documentation/corelocation/cllocationmanager/startmonitoringvisits%28%29). No continuous GPS session or app-wide location background mode is enabled. [Visit events](https://developer.apple.com/documentation/corelocation/clvisit) can be delayed or incomplete. An early arrival schedules a best-effort recheck. iOS can suspend the task. A complete departure can independently qualify and wake the app. Do not promise a notification at exactly ten minutes.

[StoreVisit](../../ios/Consumer/Study/StoreVisit.swift) uses conservative initial settings. These are pilot choices pending physical testing.

1. Require a known arrival since opt-in, horizontal accuracy within 35 m and a stay of 10 minutes to 3 hours. For completed stops require a departure within 15 minutes. Time elapsed since leaving never counts as time spent there.
2. For an ongoing stop, require a second, post-threshold fix no older than 45 seconds and within 30 m of the visit, with accuracy within 25 m and reported speed at most 1.8 m/s when available. No fresh fix means no ongoing invitation.
3. Query Apple Maps for points of interest within 150 m only after the duration and accuracy checks. Compare all returned places. A store, food market, restaurant, cafe, gas station or bakery must be within 30 m and clearly closer than its nearest competitor for both readings when available. Suppress a match with a listed hospital, pharmacy, bank, police station, school or university within 75 m of either reading. Unavailable Maps results are silent. Data quality and nearby unlisted establishments can still affect matching.
4. Limit invitations to one per visit, at least 90 minutes apart and at most three per rolling 24 hours. Only generic reminders appear on the lock screen. Tapping a current alert within 24 hours opens receipt or manual category review, even if location access has since been revoked. Disabling reminders clears invitations. A visit never proves a purchase, selects a real category or initiates a credit.

**Test without visiting a restaurant**. In the debug offline study, **Preview a receipt offer** shows the sample Dining review without granting access. Run the Swift visit tests for the timing boundary, stale fixes, ambiguous businesses, priority exclusions, duplicate delivery and daily limit. The sample review alone does not exercise Core Location.

**Before release**. On a real iPhone, repeat short and long visits, a drive-by, a crowded food court and a neighboring non-retail stop. Check delivery while locked, suspension, Settings changes, cold launch, Focus, sign-out and opt-out. Record aggregate hits, misses, false positives and latency in the controlled test, with no participant location logs. Inspect the offer request and Foundry output for the approved category only.

## Artwork and brand marks

Brand marks illustrate possible stops. They do not imply a partnership. The bundled map illustration is optional artwork.

Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), available under the [Open Database License](https://opendatacommons.org/licenses/odbl/1-0/). The bundled FlatironMap artwork was rendered from [public street and building geometry](https://api.openstreetmap.org/api/0.6/map.json?bbox=-73.9941,40.7386,-73.9851,40.7448) on December 26, 2026. The map covers about 550 m across at 40.74208° N, 73.98960° W, with north tilted 14° counterclockwise. Keep the visible credit and license link with the map.

Every picture is drawn in SwiftUI in [Art.swift](../../ios/Consumer/Art.swift) or is a bundled image in `ios/Consumer/Studies.xcassets`. The artwork requests nothing at run time and holds no Logo.dev token.

| Asset | Source | Fetched |
| --- | --- | --- |
| Booking.com | [App Store artwork](https://apps.apple.com/us/app/booking-com-hotels-travel/id367003839) | 2026-12-26 |
| Whole Foods Market | [App Store artwork](https://apps.apple.com/us/app/whole-foods-market/id320029256) | 2026-12-26 |
| American Express | [Amex app artwork](https://apps.apple.com/us/app/amex/id362348516) | 2026-12-26 |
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

The three new card icons use the 512-pixel artwork from the US App Store lookup. Each card changes all eight surrounding marks with it. Linked marks below use 100-pixel artwork from those US App Store listings, retrieved 2026-12-26. The others reuse the assets above.

| Example | Surrounding brands in display order |
| --- | --- |
| Booking.com trip confirmation | Airbnb, [Delta](https://apps.apple.com/us/app/id388491656), [Expedia](https://apps.apple.com/us/app/id427916203), [United](https://apps.apple.com/us/app/id449945214), [Hilton](https://apps.apple.com/us/app/id635150066), [American Airlines](https://apps.apple.com/us/app/id382698565), [Hotels.com](https://apps.apple.com/us/app/id284971959), [Southwest](https://apps.apple.com/us/app/id344542975) |
| Netflix cancellation | Spotify, [Hulu](https://apps.apple.com/us/app/id376510438), [Disney+](https://apps.apple.com/us/app/id1446075923), [YouTube](https://apps.apple.com/us/app/id544007664), [Paramount+](https://apps.apple.com/us/app/id530168168), [Peacock](https://apps.apple.com/us/app/id1508186374), [HBO Max](https://apps.apple.com/us/app/id1666653815), [Prime Video](https://apps.apple.com/us/app/id545519333) |
| Whole Foods receipt | Instacart, [Kroger](https://apps.apple.com/us/app/id403901186), Target, Walmart, [Publix](https://apps.apple.com/us/app/id562794249), [Safeway](https://apps.apple.com/us/app/id521487551), [Costco](https://apps.apple.com/us/app/id535509415), [ALDI](https://apps.apple.com/us/app/id429396645) |
| American Express purchase via Apple Pay | [Nike](https://apps.apple.com/us/app/id1095459556), [Sephora](https://apps.apple.com/us/app/id393328150), [IKEA](https://apps.apple.com/us/app/id1452164827), Starbucks, [Macy’s](https://apps.apple.com/us/app/id341036067), [Best Buy](https://apps.apple.com/us/app/id314855255), [Etsy](https://apps.apple.com/us/app/id477128284), [Zara](https://apps.apple.com/us/app/id547951480) |
| Uber airport ride | Lyft, [Waymo](https://apps.apple.com/us/app/id1343524838), [Curb](https://apps.apple.com/us/app/id299226386), [SIXT](https://apps.apple.com/us/app/id295079411), [Blacklane](https://apps.apple.com/us/app/id524123600), [Bolt](https://apps.apple.com/us/app/id675033630), [Grab](https://apps.apple.com/us/app/id647268330), [Avis](https://apps.apple.com/us/app/id308342527) |
| DoorDash delivery | [Uber Eats](https://apps.apple.com/us/app/id1058959277), [McDonald’s](https://apps.apple.com/us/app/id922103212), [Grubhub](https://apps.apple.com/us/app/id302920553), [Chipotle](https://apps.apple.com/us/app/id327228455), [Domino’s](https://apps.apple.com/us/app/id436491861), [Dunkin’](https://apps.apple.com/us/app/id1056813463), [Chick-fil-A](https://apps.apple.com/us/app/id488818252), [Postmates](https://apps.apple.com/us/app/id512393983) |

These marks illustrate fictional examples. They imply no partnership or live integration. Check each brand’s usage rights before public release. The Apple Pay illustration shows retailers and requests no payment data or Wallet access.

## What changed in the build checks

- The [archive check](../../ios/check-consumer-archive.py) checks both location purpose strings for optional receipt reminders and the camera purpose for scanning a private store pass. Home ZIP is always typed. A pasted pass needs no camera access.
- The app manifest declares linked name, email, user ID, coarse location (ZIP) and other account data for app functionality. It also declares linked purchase history for research with tracking off. See [Apple’s privacy manifest reference](https://developer.apple.com/documentation/bundleresources/describing-data-use-in-privacy-manifests). The archive check verifies this list and the single Google callback scheme. Review SDK disclosures and traffic before beta.
- Purchase alerts, assistant reminders, nearby reminders and [paired store push](offer-alerts.md) each have their own controls.

## Follow-ups, not built

- **Age category for app stores.** Texas SB 2420 and Utah 13-76-202 put age-category duties on apps. Apple's Declared Age Range API is the intended way to receive the age category; the typed birth date here does not satisfy those laws on its own.
- Provider configuration and verification on real devices, provider revocation, provider account linking and hosted erasure tests.
- Automatic import from individual provider accounts requires provider agreements, authorization and source-specific filters. Only a participating Square checkout has a direct pairing path. Other brand examples use selected files or manual input.
- Gating simulated credit on the reward-program box. The sample offer in the app still credits $0.25 whether or not the box is ticked.

## Open for counsel

- **COPPA.** Whether the sign-in record created before age screening is permissible, and whether a repeat attempt in the same session or after relaunch must be blocked.
- **Other states' location rules.** Opt-in and notice duties for precise location outside California and Maryland.
- **Tax forms for real payouts.** What identity and tax information must be collected, and when.
- **Apple 5.1.2(i).** Its limit on sharing data collected in the app with third parties, and how that bounds who may receive consented data.
- The Terms, Privacy Policy and notice of financial incentive shown in the app are demo text.
