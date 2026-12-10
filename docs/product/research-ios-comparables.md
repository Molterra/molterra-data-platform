# iPhone interaction study: Apple Wallet and Airbnb

December 10, 2026. The design question was what a new participant should see before they have a linked merchant, an offer or a receipt. The [Molterra prototype](../../design/participant-mvp/README.md) uses the service grid from the supplied Uber reference. Wallet and Airbnb informed what happens after someone taps a service.

## Apple Wallet

**Firsthand, US English.** We opened the built-in Wallet on a fresh iPhone 16e simulator, iOS 26.3 runtime, with no Apple Account or cards. The first launch showed a location prompt over the Wallet screen. We chose **Don’t Allow**. The title, Add Card, Search and More remained available. The empty wallet illustrated passes with colored ticket shapes and offered an action for finding passes. Tapping **Add Card** produced **Could Not Set Up Apple Pay** on this simulator. This walk-through reached the setup error. A funded card, issuer authentication and a payment were outside the test.

**Documented path for a real card.** Apple’s iPhone guide puts the choice of card and entry method after Add. For an eligible connected account, Apple’s support article shows the consent and issuer-authentication handoff, followed by balance and activity inside that card. Eligibility varies by country and issuer, and pending entries can be absent. The US support page identifies a PayPal debit card example. These are Wallet capabilities and give Molterra no access to a person’s transactions. [Apple iPhone guide](https://support.apple.com/guide/iphone/set-up-apple-pay-iph9b7f53382/ios) · [Apple’s account-activity guide, updated September 14, 2026](https://support.apple.com/en-us/111117)

**Decision for Molterra.** Show Services and an honest empty inbox before a merchant is connected. A tap on **Link a source** leads to verification with that merchant. Keep a declined notification or unavailable source recoverable from the inbox. Put pending, expired, approved and removed states on the offer or receipt they describe. Artwork gives an empty screen a recognizable subject. The label explains its action.

## Airbnb

**Firsthand, public US mobile web.** In a fresh en-US mobile Chrome context at iPhone 13 dimensions, we opened San Francisco search results and a hotel listing while signed out. The listing showed its photos and details and offered date selection. Tapping **Save to wishlist** opened a login or signup sheet requesting a phone number or email. We stopped there. This establishes the mobile-web sign-in boundary for saving. The installed iOS app and authenticated checkout were outside this test. [Search route](https://www.airbnb.com/s/San-Francisco--CA--United-States/homes) · [Listing used](https://www.airbnb.com/rooms/1650471913767690389)

**Published iPhone imagery and policy.** Airbnb’s May 13, 2025 release images show a small dimensional symbol above each of three category labels. A line under the selected category marks the current section. Photography dominates individual listings. The published Trips screen groups dated events such as check-in by day. Airbnb’s Help Center places guest identity verification at booking a stay, service or experience. The dated images document that release. The independent exercises above do not establish the layout of every later app version. [Airbnb’s original screens](https://news.airbnb.com/product-releases/airbnb-2025-summer-release) · [US iPhone listing](https://apps.apple.com/us/app/airbnb/id401626263) · [Guest identity verification](https://www.airbnb.com/help/article/1237)

**Decision for Molterra.** Use one recognizable object and a short label per service tile. Let the participant explore before enrollment. Once an action needs identity or consent, name the merchant, field, purpose and immediate effect on that screen. Keep completed decisions in History, arranged by date. A receipt must continue to identify exactly which category was shared and when its own retention ends.

## Check the design with a participant

| Starting condition | Task | Observable result |
| --- | --- | --- |
| New install with no source | Find out what can be shared, then open Offers. | The participant can identify the purchase-category study and reach an empty inbox without granting permissions. |
| One merchant linked, notifications off | Discover an offer, read its terms and decline it. | The manual path works. The participant can find the decision and distinguish it from an earned credit. |
| One earlier category-only receipt | Allow future linkage, approve a new linked offer and find both receipts. | The participant can explain which decision permits linkage and identify the two independent retention deadlines. |
