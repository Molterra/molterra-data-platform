# Molterra Data for internal TestFlight

**Do not distribute this build yet.** The study remains simulated, but [connected sign-in and optional account storage](consumer-onboarding.md#connected-setup-synthetic-tests-only) require provider provisioning, an HTTPS backend, an erasure drill and privacy review before any real participant. Confirm provider revocation, abuse prevention and underage account handling first.

**Use a new app record on Molterra’s existing team.** Leave `MolterraStore`, bundle `co.molterra.ios`, [App Store ID 6810521901](https://apps.apple.com/us/app/molterra-meeting-notes/id6810521901) and its testers unchanged. The app name and bundle ID are selected. The SKU and store metadata are proposed. Verify availability, membership and permissions in Apple’s portals before registration.

| Setting | Consumer app |
| --- | --- |
| Name and primary language | Molterra Data · English (U.S.) |
| Platform | iOS · iPhone · iOS 17 or later |
| Apple team | `HPCAZT5385` |
| Explicit bundle ID | `co.molterra.consumer` |
| Internal SKU | `MOLTERRA-CONSUMER-IOS` |
| Xcode target and shared scheme | `MolterraConsumer` |
| First candidate | Version `1.0` · build `1` |

## Prepare the Apple account

1. **Product owner** — Confirm the planned public product helps participants choose, review and withdraw contributions. Compare it with the shipping meeting recorder. Document the distinct user benefit and screenshots. A renamed copy risks rejection under [App Review §§4.2–4.3](https://developer.apple.com/app-store/review/guidelines/#minimum-functionality).
2. **Account Holder** — Check [membership](https://developer.apple.com/account/) and [App Store Connect](https://appstoreconnect.apple.com/) → Business. Review and accept any required agreements personally. Apple blocks new records while required terms are outstanding. [Agreement guidance](https://developer.apple.com/help/app-store-connect/manage-agreements/sign-and-update-agreements/)
3. **Account Holder or Admin** — In [Identifiers](https://developer.apple.com/account/resources/identifiers/list), check for the exact ID. If available, choose **+ → App IDs → App → Explicit**. Enter the name and bundle ID above. Enable Sign in with Apple and Push Notifications for the consumer entitlement. Verify the provisioning profile before distributing. See [store alert setup](offer-alerts.md). The sample needs no microphone, background audio, Wallet or health access. [App ID instructions](https://developer.apple.com/help/account/identifiers/register-an-app-id/)
4. **Account Holder, Admin or App Manager** — In [Apps](https://appstoreconnect.apple.com/apps), choose **+ → New App**. Enter the proposed values, select the matching ID, limit access to the release team and create the record. Save its new Apple ID. [Apple locks the SKU at creation and the bundle ID after the first upload](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/). Resolve naming conflicts before proceeding.
5. **Privacy owner** — Review the account policy under **Privacy → Privacy policy**. Publish a matching accessible policy on a Molterra-controlled site and enter its URL in App Store Connect before distribution. Verify the app links to the approved policy and confirm the release build’s actual data behavior. [Privacy guidance](https://developer.apple.com/app-store/review/guidelines/#data-collection-and-storage)

## Deliver the first internal build

1. Follow the [release checks](../release-governance.md). Record the reviewed commit, tests and actual version/build. Check the number is unused. Use [Xcode 26 or later with iOS SDK 26 or later](https://developer.apple.com/support/upcoming-requirements/).
2. Open `ios/Molterra.xcodeproj`, select **MolterraConsumer** and check **Signing & Capabilities** for the consumer ID and team. Use automatic signing. Choose **Any iOS Device** and **Product → Archive** with Release configuration. Inspect the archive’s identifier, icon, privacy manifest, permissions and entitlements. Stop if any legacy recording or server settings appear.
3. **Account Holder, Admin, App Manager or Developer** — In Organizer, select the consumer archive and choose **Distribute App → TestFlight Internal Only**. Confirm the destination and [upload](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/). An unsigned archive alone cannot reach testers.
4. In the new record’s **TestFlight** tab, wait for processing. Resolve warnings and [export compliance](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-export-compliance-information-for-beta-builds/) for this binary. Confirm the build number and internal designation.
5. Create a **Molterra Data Internal** group with automatic distribution off. Add the processed build, paste the test instructions below and invite only approved App Store Connect users with access to this app. [Internal testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/) supports up to 100 testers for up to 90 days per build.
6. Verify installation on a physical iPhone alongside the existing app. Record the device, OS, commit, app record number, processed build number, test date and results. Keep signing material and credentials out of Git.

### Beta description

> Molterra Data lets you try a research invitation before sharing anything. Review the terms, choose a sample purchase category or decline the offer, and see a decision receipt. You can remove the category and keep the simulated credit for the rest of the session. Sign in with Apple, Google or an emailed code. Saving setup is optional.

### Review notes for this build

> Open Services → Sample checkout → Connect sample source → Review offer. Choose a category to enable approval, or decline without choosing one. Privacy → Remove category clears an approved category. Privacy → Reset demo starts over. The merchant link, checkout and credits are simulations. No real purchase or payment is involved. This app is separate from Molterra Meeting Notes and has no access to recordings.

### What to Test

> Sign in with a test account, then try the sample. Connect the simulated source and review an offer. Can you tell what would be shared, with whom, why, for how long, when the offer expires and what the reward would be? Decline one offer and check that you earn nothing. Choose Privacy → Reset demo, reconnect the sample and accept another offer. Review the decision receipt and remove the category. Check that you receive only one simulated credit. Sign out, sign in with the same method, check saved preferences and delete the test account. Report anything unclear through TestFlight. All examples are fictional and credits have no cash value.

## Before expanding access

- **External testers** — Upload a new build through **App Store Connect**. Internal-only builds cannot go to external testers or customers. Supply a beta description, feedback email, review contact and any required access. Submit the first external build for [TestFlight App Review](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/).
- **Real data** — Meet the [authenticated pilot milestones](../architecture.md#pilot-decisions-and-evidence). Verify consent, withdrawal, expiry and deletion through downstream systems. Publish an accessible privacy policy, reconcile actual traffic with App Privacy disclosures and provide in-app account deletion if accounts can be created. [§5.1](https://developer.apple.com/app-store/review/guidelines/#privacy) limits third-party sharing. Consent alone does not permit licensing app data for independent lab or investment research.
- **AI check-ins** — Verify the [device checklist](consumer-onboarding.md#ai-check-ins) on a signed iPhone. Confirm zero shortcut input fields, no network activity on invocation and an equivalent Inbox path without notification permission.
- **Rewards** — Keep credits simulated throughout TestFlight. [§2.2](https://developer.apple.com/app-store/review/guidelines/#beta-testing) prohibits compensating people in exchange for TestFlight distribution. Review the production incentive model and test payout reconciliation separately. Keep notification and tracking permissions optional.
- **Public release** — Replace the sample with a complete product. Verify review access, support and privacy links, screenshots, age rating, territories and pricing. Select the processed release build, then [submit for App Review](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/).
