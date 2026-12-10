# App Review evidence packet

Create one release ticket per candidate. Record the Git SHA, Apple team, bundle ID, marketing version, build number, storefronts, submission owner and decision date. Link private evidence from the ticket. The examples here use synthetic people. Keep credentials in App Store Connect’s private review fields. [Apple’s App Review information fields](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)

## What we verified on December 9, 2026

| Check | Result | What the release owner still needs |
| --- | --- | --- |
| Native archive from `40484dc` | A Release device archive of `MolterraStore` built locally with signing disabled. The archive reports `co.molterra.ios`, version `0.2.4 (1)`, iPhoneOS SDK 26.2, the Core HTTPS API and the audio background mode. Its embedded manifest declares seven collected data types and tracking disabled. | Generate the privacy report and inspect the entitlements of the signed **distribution** archive. Confirm the bundle, seller, approved SDK, unused build number and processed upload in Connect. |
| Public policy, terms, support and processors | Opened all four links from Account in a fresh browser. Privacy and Trust identify processing for the meeting product, and Support provides a contact. The policy page had no mention of purchase categories. | Before adding a contribution flow, publish a policy covering the actual study, recipients, retention, deletion and contact. Read it on an iPhone and reconcile it with egress and App Privacy. |
| App record and reviewer access | The repo identifies record `6810521901`. Apple’s public US lookup returned zero records in this check. | Verify the record and storefront state in the signed-in team. Attach the version page and a clean-device walkthrough using an isolated reviewer account. |
| Consumer offer service | Disposable PostgreSQL 16.14 passed migrations and the 50-test foundation suite. The Expo iOS bundle exported. | Demonstrate the same decisions inside the signed native candidate. The existing native entry point opens the meeting workspace. Eligibility, push, payouts and downstream access each require evidence for the deployment being reviewed. |

[Store configuration](../../ios/Config/Store.xcconfig) · [Account links](../../ios/Molterra/AccountView.swift) · [Native entry point](../../ios/Molterra/MolterraApp.swift) · [Public Apple lookup](https://itunes.apple.com/lookup?id=6810521901&country=us)

## Rehearse the private review notes

Replace every bracketed entry with an observed result from the selected build. Only describe features present in that build. A temporary account must stay usable throughout review. Give Apple the real customer flow with isolated synthetic data and identify its setup in the notes. Disclose any server flags. [Apple completeness and metadata requirements](https://developer.apple.com/app-store/review/guidelines/#performance)

| Reviewer action | What to put in the notes and what to verify |
| --- | --- |
| Start fresh | Enter the monitored contact and non-expiring demo credentials in the designated fields. Specify [build], [environment] and [taps from launch]. Run again from another network without employee OTP, VPN or invitation dependencies. |
| Use the recorder | Open [synthetic workspace]. Try recording or importing a synthetic clip, read the AI permission, decline, retry, approve and stop. Give exact taps to see the recording indicator, resulting note and pause control. Verify the refusal path and that previous recordings survive a supported upgrade. |
| Exercise the study, once implemented | Open [native entry point] and [seeded pending offer]. Explicitly identify the synthetic merchant event. Give the exact expiry/time zone, recipient, purpose, retained field, duration and reward shown. Demonstrate manual accept with notifications and analytics disabled, decline on a second fixture, and reload after a dropped response. State whether the build simulates rewards and what is actually redeemable. |
| Verify the optional Shortcut, if included | Supply the supported iOS version, exact action name, expected on-device result and normal inbox route. Cancel the Apple handoff, deny alerts and repeat the manual path. Record which inputs and permissions the action uses. Attach a physical-device recording for behavior the reviewer cannot reproduce with fixtures. |
| Delete and get support | Use a separate disposable account. Specify the Account → Delete account path and the verified completion time. Check local content, sessions, Core and every enabled consumer destination. Describe precisely which accounting records survive, for how long and why. Provide an accessible support contact. |

## Screen every version for changes in scope

Record **applies**, **absent in this build** or **unresolved** for each row. Name the owner and the test, entitlement, screenshot or supplier agreement behind the result. Handle privacy, health, Wallet, AI, buyer distribution and incentives in the [feature risk register](app-review-risk-register.md).

| Apple review area | Question for this product |
| --- | --- |
| Safety, reporting and children · §§1.2, 1.3, 1.5–1.6, 5.1.4 | Who can see uploaded recordings or AI-generated content? Inventory shared-workspace audiences and any posting, discovery or messaging. Where UGC rules apply, test filtering, reporting, timely response, blocking and a reachable contact. Record audience, minors’ access and geographic eligibility for a paid study. [Safety](https://developer.apple.com/app-store/review/guidelines/#safety) |
| Performance and platform use · §§2.1–2.5 | Rehearse fresh install and upgrade, outage and denied access. Confirm working support links, approved public APIs, accessible review access, active endpoints, accurate metadata and supported SDK. Review background modes, embedded SDKs, capabilities and OS-specific fallback in the shipping target. [Performance](https://developer.apple.com/app-store/review/guidelines/#performance) |
| Business model · §§3.1–3.2 | Trace payments in both directions. Who buys digital features, on which storefront and by what mechanism? Verify the conditions for any enterprise, companion-app or regional exception before linking to billing. Assess participant disbursement separately. If deposits, prizes, referrals or chance-based rewards enter scope, reassess eligibility, contests and applicable financial rules before enabling them. [Business](https://developer.apple.com/app-store/review/guidelines/#business) |
| Design and login · §§4.1–4.3, 4.5, 4.8 | Does the native app deliver a useful experience with system permissions off? Do notifications and Shortcuts serve that experience? Check whether the update still serves existing users. If a third-party service starts authenticating the primary account, review equivalent login and exceptions. The current sign-in uses Molterra’s own service. [Design](https://developer.apple.com/app-store/review/guidelines/#design) |
| Legal and intellectual property · §§5.1–5.3 | Check merchant and processor rights for every launch territory and purpose. Confirm rights for marks, app screenshots, imported content and promotional claims. Identify each regulated activity before expanding the merchant, age group, field or destination. [Legal](https://developer.apple.com/app-store/review/guidelines/#legal) |

Record **submit**, **revise** or **hold** per candidate, with signed-in agreement status from the Account Holder and a named owner for each unresolved item. Record Apple’s actual review decision and any follow-up in the same ticket. [Submission runbook](app-store-submission.md)
