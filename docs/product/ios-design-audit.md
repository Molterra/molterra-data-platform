# Molterra participant app design audit

**December 10, 2026 · US English.** A first-time participant should be able to answer three questions from the landing screen. Where are my offers? What do I need to connect? Where can I check what I previously shared? The supplied Uber Services screenshot informed the layout. We used Uber’s rider experience, Kalshi, Apple Wallet and Airbnb to examine the decisions behind it. [Participant prototype](../../design/participant-mvp/README.md)

## What we observed

| App | Tested surface and stopping point | What carries over to Molterra |
| --- | --- | --- |
| **Uber** | The supplied screen and Uber’s published rider UI show two wide service tiles, compact illustrated choices, section dividers and labeled bottom navigation. We reviewed eight US iPhone promotional images and its official walkthrough. The signed-out rider website exposed pickup and destination. Its signup screen offered one phone-or-email field and a single primary Continue action. The personalized native home, ride and receipt were outside the session. [Uber research and primary sources](research-ios-uber.md) | Make **Find offers** and **Link a source** the two largest targets. Give secondary services distinct objects and short captions. Reserve one strong, named action for a decision screen. |
| **Kalshi** | The official signed-out web demo let us open an event, choose an outcome and inspect an order ticket. Submission led to signup. Four US iPhone promotional images supplied the visual evidence. A filled order and personal portfolio were outside the session. [Kalshi research and primary sources](research-ios-kalshi.md) | A selection opens a review state. Choosing **Dining** cannot create a contribution or credit by itself. Show the terms before **Share category** and keep **Decline offer** visible. |
| **Apple Wallet** | On a fresh US-English iPhone 16e simulator with iOS 26.3, we denied Wallet’s location request. The empty wallet and its Add Card control still worked. Tapping Add Card reached a setup error. Apple’s guide documents the later issuer consent and activity flow for eligible cards. [Wallet walkthrough and Apple sources](research-ios-comparables.md#apple-wallet) | A participant can open an empty inbox before enabling anything. Keep source verification specific to that merchant and keep the manual inbox available when reminders are off. |
| **Airbnb** | In signed-out mobile web, we browsed San Francisco search results and opened a hotel detail page. Saving it opened a login sheet. Airbnb’s May 2025 published iPhone imagery shows dimensional symbols for service categories, photography for individual listings and dated entries in Trips. We did not operate a signed-in native booking. [Airbnb walkthrough and primary sources](research-ios-comparables.md#airbnb) | Show what a service does before asking for identity or data. Use a recognizable image for the task, then put completed decisions in a dated history. |

Our **Molterra test persona** is a fictional participant with no merchant connected, no open offer and no shared category. In the local prototype they connect the synthetic merchant, receive an offer, choose one category and get one simulated USD 0.25 credit on acceptance. They can later opt in to linking future contributions and compare the two receipts. These are local fixtures. The external tests used public, signed-out or simulator states. No real Uber rider profile was created.

## Patterns across the four apps

1. **Give a service a silhouette.** Uber’s car and parcel and Airbnb’s service illustrations can be distinguished before reading the label. Our two largest tiles use a receipt printer with a visible roll for **Find offers** and an upright grocery bag for **Link a source**. The object identifies the task and the label names the action. The four bottom tabs use simpler symbols that remain legible at navigation size. [Uber Services](research-ios-uber.md) · [Airbnb service categories](research-ios-comparables.md#airbnb)
2. **Ask at the moment the answer matters.** Airbnb lets a visitor inspect a listing before asking them to sign in to save it. Kalshi lets a visitor inspect an outcome and proposed order before asking them to register. Molterra opens at Services. Entering Inbox, reviewing the study or opening a category selector each leaves the participant’s sharing decision untouched. **Share category** is the commit point. [Airbnb save flow](research-ios-comparables.md#airbnb) · [Kalshi demo ticket](research-ios-kalshi.md)
3. **Give a completed action a place to return to.** Uber’s documented trip receipt and Airbnb’s dated Trips entries make a past action findable from a stable destination. Molterra’s History entry opens the original decision with the category, recipient, reward and retention end. Someone who dismisses a reminder can still find the offer in Inbox. [Uber activity and receipts](research-ios-uber.md) · [Trips and Wallet observations](research-ios-comparables.md)

## The 390 × 844 design

These are Molterra’s design coordinates, measured from the top-left of its 390 × 844 frame. Sizes in the screenshot export are pixels at 1×. They describe the current prototype. [Screen definitions](../../design/participant-mvp/screen-kit.js) · [Original service artwork](../../design/participant-mvp/art/)

| Element | Implemented treatment |
| --- | --- |
| Identity and type | A horizontal black Molterra wordmark at (20, 22). The Services title starts at (20, 66) in DM Sans, size 38, weight 800, tracking −1.8. Sections use size 23 and weight 750. Primary text is `#101010` on white. Secondary text is `#555555`. |
| Featured services | At y=168, 170 × 111 tiles start at x=20 and x=200. Each has radius 13, a `#F3F3F3` surface, a 73 × 73 image toward the upper right and a 19-unit label at the lower left. A receipt printer represents offers. A grocery bag represents the merchant source. |
| Compact services | At y=294, four 80 × 64 surfaces start at x=20, 110, 200 and 290. Each 80 × 96 tap area includes its caption. History uses a file box, Shortcuts a desk bell, Privacy a padlock and Study clipped index cards. The six original 192 × 192 transparent PNGs use a consistent studio-rendered viewpoint. |
| Details and actions | An 8-unit full-width divider at y=412 introduces the purchase study. Rows explain the simulated reward, connected sources and study permissions. On decision screens, the primary button is 350 × 52 with a dark fill and an explicit verb. |
| Navigation | **Services · Inbox · History · Privacy** occupy four equal-width tabs in an 86-unit bottom band starting at y=758. A 28 × 3 marker, stronger text weight and darker glyph identify the selected tab. |

## Mobile Safari check

On an iPhone 16e simulator running iOS 26.3, the local prototype loaded its six illustrations and purchase-study rows in Safari. Tapping **Find offers** from an unlinked participant’s account opened the empty inbox with **No open offers** and **Connect a source**. With Safari’s address bar expanded, all four tabs remained visible above it while the study rows scrolled. Each tab offered an 86-point-high touch target. Tapping **History** opened **Your history**. The participant was a local Molterra fixture. [Interactive prototype](../../design/participant-mvp/prototype.html)

## What still needs hands-on testing

The public images establish a visual hierarchy. They cannot establish the timing of permission prompts, the receipt after a real ride, or the treatment of an order that filled. For follow-up research, use an authorized rider account for Uber’s personalized Services and completed-trip receipt, an eligible Kalshi demo account for a simulated submission and portfolio, a supported device and issuer for Wallet’s connected-card path, and an authorized Airbnb test account for native saving and Trips. Record the device, app version, country and account state for each result.

Motion timing, haptics, VoiceOver reading order, Dynamic Type reflow, keyboard avoidance and system sheet dismissal need an installed iPhone build. Treat the 390 × 844 measurements as a reference for layout. On a physical phone, check that the longest category and all six consent terms remain readable at the largest accessibility text size, that VoiceOver names each service once, and that dismissing a sheet returns focus to its originating control.

For Molterra, run those checks with synthetic participants first. Ask someone to find an empty inbox, decline an offer with notifications disabled, then identify which of two accepted receipts permits study linkage. Record wrong turns and the words participants use to explain each choice. Keep the Shortcut import and merchant verification on the [physical-device acceptance matrix](mvp-test-matrix.md).
