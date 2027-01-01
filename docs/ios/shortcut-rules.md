# Set up a reminder on iPhone

For the shortest hotel flow, choose one assistant and one booking source. Each rule needs a one-time setup on that iPhone. You can still review a purchase through Inbox with all reminders off.

## Prebuilt actions

Molterra publishes seven fixed actions on install. No file, input variable, message, card number, prompt or reply is accepted. On iOS 26, open **Automation → +** in Shortcuts, select the trigger, choose immediate execution if available, then select the action below. Search for its name under Molterra Data if necessary. On iOS 27, add the action and choose **Edit → Automation**. Users enable their own triggers.

| Trigger | Action |
| --- | --- |
| App closes | ChatGPT Check-In, Gemini Check-In or Claude Check-In |
| Email matching your receipt or booking filter | Receipt Email or Hotel Email |
| Selected Wallet transaction | Wallet Tap |
| Confirmation message | Order Text |

Use the **Remind Me After** action for a custom rule, including the notification-specific labels in the next section. A preset cannot silently enroll an account or listen to the notification feed.

## Start in Molterra Data

1. In **Services → AI check-ins**, choose your assistant and turn on reminders. For booking or purchase rules, tap the **Offer alerts** bell on Services and choose **Turn on purchase alerts** separately.
2. Pick a guide. The guide shows the preset or **Remind Me After** label to select. “Review now” takes you through the same questions without installing a rule.
3. In Shortcuts, create the automation below yourself. Choosing a logo in Molterra does not connect an account. The rule label is a suggestion you can correct. Never pass notification content, messages, prompts, responses, files or card details to the action.

## A notification from a selected app on iOS 27

1. Open Shortcuts, create a shortcut and add **Molterra Data → Remind Me After**. Pick a fixed label from the table. Don't use Ask Each Time or Shortcut Input.
2. Tap **Edit → Automation → Notification**. Choose the one source app, then **Add Filter**. Match the title, subtitle or message using a distinctive phrase from one of its actual alerts. Example wording varies by provider, language and notification settings. Never choose Molterra Data as the trigger.
3. Choose automatic execution if offered. Save the shortcut and follow any system prompts. Repeat for the next source. A permission prompt, Focus or lock state can delay a reminder. Test on the intended iOS build.

| What you want to review | Filter to try in Shortcuts | Label in Remind Me After |
| --- | --- | --- |
| AI replies | In ChatGPT, Gemini or Claude, use the wording of a real reply-ready alert if the app sends one | ChatGPT notification, Gemini notification or Claude notification |
| Hotel booking | Hotel app message containing “reservation confirmed” | Hotel notification |
| Orders | Store app title containing “order confirmed” | Order notification |
| Rides | Ride app message containing “trip complete” | Ride notification |
| Flights | Airline message containing “ticket issued” | Flight notification |
| Subscription renewals | Service message containing “renewed” | Renewal notification |
| Other purchases | A purchase confirmation from a specific merchant app | Other purchase notification |

For a screenshot reminder, select **Screenshot saved** and use **Edit → Automation → Screenshot → Photos** instead. This can fire for unrelated screenshots. A tap opens a picker for one item. No screenshot is attached automatically.

Apple demonstrates [per-app notification filters and the screenshot event](https://developer.apple.com/videos/play/wwdc2026/310/) and documents [adding a trigger](https://support.apple.com/guide/shortcuts/add-automations-apdfbdbd7123/ios). Our iOS 26 simulator can preview these guides and exercise their review destinations. Validate actual triggers on a physical iOS 27 phone before release.

## Other ways to check in

On iOS 26 open **Shortcuts → Automation → +**, choose the trigger in the table and select **Run Immediately** where available. Choose **Next → New Blank Automation → Molterra Data → Remind Me After**, select the label and save. On iOS 27 you can start with the action and add the trigger from Edit.

| Trigger | Label |
| --- | --- |
| [App](https://support.apple.com/en-in/guide/shortcuts/apde31e9638b/ios) → one assistant → Is Closed | Leaving ChatGPT, Leaving Gemini or Leaving Claude |
| App → a store app → Is Closed | Leaving a shopping app |
| [Email](https://support.apple.com/en-in/guide/shortcuts/apdd711f9dff/ios) → hotel sender and Subject Contains “reservation confirmed” | Hotel email |
| Email → store sender and Subject Contains “receipt” | Receipt email |
| Message → store sender and Message Contains “order confirmed” | Confirmation text |
| [Transaction](https://support.apple.com/en-in/guide/shortcuts/apd65c67538a/ios) → supported Wallet card | Wallet tap |

A switch away from an app counts as closing it. A tap can fail and a matching message can be a cancellation. Avoid several rules for the same event.

For a routed AI question, create a shortcut with **Ask for Input → [Use Model](https://support.apple.com/guide/shortcuts/use-apple-intelligence-in-shortcuts-tpg3vrvwmclv/ios) → Extension Model (ChatGPT)** on a supported phone. Pass the question to the model. Add **If** the result has any value, **Remind Me After → ChatGPT step**, **End If** and **Show Result** with the original model output explicitly selected. For a provider action that returns text, use **Gemini step** or **Claude step** as appropriate. Model availability, provider terms and any provider confirmation prompts still apply. You can also say “Siri, check in with Molterra Data” for the generic action. Molterra cannot listen to unrelated Siri requests.

## What counts as evidence

- **Reported by you.** Anyone can edit or run a shortcut. A reminder never verifies the author, a prompt, a response or a completed purchase. Photos and files are also user-supplied. Check the suggested source and topic before saving.
- **Answer received in Molterra.** On a supported iPhone, open **AI check-ins → Ask on this iPhone**. Choose a topic and ask a shopping question. Only a nonempty response from [Apple’s on-device model](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel) enables the save option. A response could be a refusal or contain mistakes. This is a local observation, with no independently verifiable transcript or provider signature. The app discards the text on close.
- **Linked by you.** If you privately saved Hotels, a later hotel review can show that earlier step. Decide whether it helped. The link starts off. A [paired checkout](offer-alerts.md) is independently validated for an eligible transaction only. No rule grants credit.

## Privacy and release checks

An ordinary app can retrieve [its own delivered notifications](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/getdeliverednotifications(completionhandler:)). Apple's [accessory agreement](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/) restricts forwarding to authorized accessories and prohibits profiling. [App Review §§2.2, 2.5.14, 4.5.4 and 5.1](https://developer.apple.com/app-store/review/guidelines/) inform the pilot limits. Participation, alerts and optional research remain separate. Research is private. Only an explicitly approved purchase category can reach the study or Foundry. TestFlight credits are simulated. A new recipient, incentive model or cross-company use needs a separate policy review.

Turning a reminder off clears its local notification. Sign-out or reset turns off both channels. Delete personal automations separately in Shortcuts. The app coalesces local alerts within each channel for 30 minutes while it remembers the last submission or sees a recent delivered alert. Test alerts bypass this. Rule labels only prefill a review for 24 hours after delivery. They can remain in iOS notification metadata until removed. No background log records skipped events.

Before release, test positive and negative notification filters, manual shortcut runs, no source alert, app switches without questions, screenshots saved outside Photos, missed or failed taps, permission denial, cold launch, Focus, expiry, disabling and sign-out. Check that lock-screen copy never includes sources or content. Exercise Apple Intelligence unavailable, refusal, cancellation and successful answer paths on hardware. Verify an edited source, a declined link, clearing history and unchanged category-only requests. Roll back the app changes to remove the new action without changing backend data or the two legacy actions.
