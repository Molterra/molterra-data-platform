# Purchase reminders in Shortcuts

**Show Molterra Reminder** is available in Shortcuts as soon as the iPhone app is installed. A person can run it from Shortcuts, Siri or Spotlight, even before signing in. It returns a fixed reminder. Siri or Shortcuts controls how it is presented. The action takes no input, contacts no server and records no event. An offer and its reward still require an eligible source and a separate participant decision. [Apple App Shortcuts](https://developer.apple.com/design/human-interface-guidelines/app-shortcuts) · [Pilot consent flow](../architecture.md#the-transaction)

## What the participant does

1. On iOS 27 or later, tap **Add purchase reminder** in Account. The control appears when the build includes a verified team template. People can skip setup and keep using Molterra.
2. Review the prebuilt shortcut in Apple's interface and tap **Add Shortcut** or **Get Shortcut**. Confirm the selected merchant app if Apple asks. Check that the automation is enabled on this iPhone and switch it on if needed. The team supplies the trigger and action. The proposed setup requires no typing or action editing. [Apple’s shared shortcut flow](https://support.apple.com/en-am/guide/shortcuts/apdf01f8c054/10.0/ios/27) · [Shared automations in iOS 27](https://support.apple.com/en-us/149045)

When native merchant enrollment ships, offer the same link on its confirmation screen so a shopper can opt in there without searching Account. Keep it optional and show it only for the relevant merchant.

On an older supported iPhone, with an unavailable template, or after dismissing an Apple prompt, use **Show Molterra Reminder** manually. A person can remove the trigger in Shortcuts or delete the imported shortcut. Apple disables synced automations on other devices by default. Opening a link alone does not establish that the automation is active. [Apple’s automation controls](https://support.apple.com/en-om/guide/shortcuts/apdfbdbd7123/10.0/ios/27) · [Device-specific enablement](https://support.apple.com/en-euro/guide/shortcuts/apd690170742/10.0/ios/27)

## Prepare the template once

1. Install the intended Molterra build on an iOS 27 iPhone. In Shortcuts, create a shortcut with a single **Show Molterra Reminder** action. Use the target bundle that participants will install. Development and Store builds have distinct identities. [iPhone schemes](../../ios/README.md)
2. In **Edit → Automation**, choose **Notification** and the one merchant app authorized for the pilot. Configure its agreed filter in the template. For QA, use a test app and a fixed neutral title such as “Sample checkout ready.” Leave the action input empty. The source notification’s title, body and any incidental personal details stay outside Molterra. Wallet card selection and screenshot triggers are separate experiments. [Apple’s event triggers](https://support.apple.com/en-by/guide/shortcuts/apd932ff833f/10.0/ios/27)
3. Use **Share → Copy iCloud Link** from the team-controlled template. On a second iPhone with a clean install, import the shared copy and verify its one trigger and one action. Send a matching and a nonmatching test notification. Repeat with **MolterraStore** (`co.molterra.ios`) and the approved merchant configuration before enabling it for participants.
4. Set the public build setting `MOLTERRA_REMINDER_TEMPLATE_URL` separately for each build configuration to the link tested with its bundle. In the repo’s xcconfigs, write `https:$(SLASH)$(SLASH)www.icloud.com/shortcuts/<id>`, replacing `<id>` with Apple's actual share ID. This preserves both slashes during xcconfig parsing. Leave the value empty until the template passes device checks. When the actions, merchant app or filter change, test the replacement link before shipping it.

## Validate the setup time

The release URL, tap count and unattended behavior still require verification on physical iPhones. These are proposed release targets. Time a first-time participant from tapping **Add purchase reminder** until the imported trigger is enabled. Confirm success with a synthetic merchant notification. Record taps and elapsed seconds separately from notification delivery delay. Count people who cancel or abandon in the completion denominator. Capture aggregate observations from the pilot session without logging notifications or adding app analytics.

| Check | Target or evidence |
| --- | --- |
| Setup effort | Zero typing and zero actions assembled by participants. Target median ≤20 seconds, p90 ≤45 seconds and ≥90% verified completions among people who started. Report the sample size and iOS versions with the results. |
| Repeat and recovery | Try importing twice, disabling the trigger, installing again, switching devices, and cancelling or denying a prompt. Record any duplicate reminder or additional confirmation. The manual action remains available. |
| Delivery and privacy | Test locked and unlocked, Focus on and off, merchant alerts off, and a different app sending the same title. Record whether the OS displays, delays or asks to run the reminder. Verify one generic reminder for a matching event in the supported configuration and zero Molterra network requests from the action. |
