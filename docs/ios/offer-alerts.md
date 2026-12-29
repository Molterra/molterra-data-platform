# Offer alerts and private history

## From an alert to a contribution

A person can act from a notification or open **Inbox → Review a purchase**. Either way they can pick one of the suggested topics, review the actual quote and approve or leave. A screenshot is optional. The six quick choices give priority to open research topics. Selecting a topic with an earlier match asks whether the two belong together. The link is off until the participant selects it.

| Trigger | What happens | Limitation |
| --- | --- | --- |
| Paired Square checkout | A verified, matched purchase queues a generic Apple push for the opted-in phone. The notification opens its offer after sign-in and revalidation. | Requires a participating store, Apple configuration and a running worker. The Inbox works without push. |
| Mail rule | In Shortcuts, choose an [Email automation](https://support.apple.com/guide/shortcuts/communication-triggers-apdd711f9dff/ios) filtered by sender or subject. Choose Run Immediately and add **Purchase Check-In**. | The action receives no message or sender. A matching message could be a cancellation. |
| Wallet tap | Choose [Transaction](https://support.apple.com/en-euro/guide/shortcuts/apd65c67538a/ios) in Shortcuts, select a supported card and add the same action. | A tap alone cannot establish a completed sale. |
| AI assistant | Set up [AI Check-In](consumer-onboarding.md#ai-check-ins) and choose **Still researching? Save a topic**. | Leaving an app says nothing about whether a prompt was submitted. |
| Receipt folder | A new readable file can trigger an alert when the app checks the selected folder on return or Inbox refresh. | Session-only file access. Store and file references for local alerts live in memory. |
| Manual capture | Choose **Services → Add to your story** and use Photos, Files or a short note. | One image, text file or the first page of a PDF, up to 8 MiB. Suggestions can be edited. |

Turn local reminders on or off in **Offer alerts**. Run the test alert there. A generic hint can open a check-in without an existing offer. It mentions a possible simulated credit. A paired store alert shows the checked quote. Neither delivery nor dismissal authorizes a contribution. The operating system can delay delivery. After a cold launch the app requires sign-in before opening a store offer. A missing or stale offer falls back to Inbox.

## Try the hotel example

In the offline demo, choose **Add to your story → Try a hotel search → Save privately**. Close the sheet, then choose **Add to your story → Try a hotel confirmation**. Select the earlier ChatGPT step if it informed the purchase. Review the category and simulate an approval. History groups those steps. Clear either step or clear private history. Demo state ends on quit.

The signed-in version uses a protected, backup-excluded file on this iPhone. The service returns a stable account scope to an authenticated session. A different account gets a different scope. The phone uses it to reopen the archive across sessions. A missing scope or unreadable archive gives a clearly labeled session-only history. Entries expire after 30 days and are pruned on load, foreground, or while active. A dormant encrypted file can remain on disk until next use. Clear it from History. Closing a session releases the key. Deleting the account clears the active archive and ends access to that account scope. Other devices do not sync the private history.

A local step holds only a topic, source, stage, time, local ID, optional link, optional offer reference and a file fingerprint for exact repeat detection. Duplicates in that history are blocked. This does not establish authenticity or prevent modified files, clearing the archive or submissions from another phone. Only the approved pilot category can enter the decision API. Hotels maps to Other. The merchant, search, photo, extracted text and links stay private. The research step earns nothing. The existing server decision and ledger still govern a $0.25 simulated USD credit. TestFlight pays no cash.

## Run paired store alerts

1. Apply the database migrations as the schema owner. Use the consumer service role for the API and the worker. Enable Push Notifications for the consumer App ID and refresh its provisioning profiles. Leave Meeting Notes unchanged.
2. Use separate sandbox and production databases. Configure the same `APNS_ENV` (sandbox or production) in the consumer API and the worker. Debug uses sandbox and distributed builds use production. Keep `APNS_TEAM_ID`, `APNS_KEY_ID` and `APNS_PRIVATE_KEY` in the worker secret environment only. Start `npm run alerts:dispatch` with `DATABASE_URL`. [Apple token authentication](https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns) · [Apple request headers](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns)
3. Pair a store. Choose **Notify me after checkout** and confirm on that phone. This opts into one destination per enrollment for 30 days. Turn it off under Offer alerts. Renew after expiry or a device change. The OS notification permission by itself sends no token.
4. Use a signed sandbox checkout on a physical phone. Check cold and warm launches, expiry, refund, a different account, permission denial, repeated deliveries, disconnect, erasure and sign-out. Verify the category still requires approval. Monitor the worker and failures before rollout. Apple acceptance and on-screen delivery are separate observations.

The source transaction replaces the pending pointer with the newest eligible offer. Other offers remain in Inbox. The worker checks the enrollment, quote, refund, expiry and decision under a cursor lock. It retries a transport failure up to five attempts with backoff and the same collapse ID. A 410 removes the destination. Successful requests start a 30-minute quiet period. A provider outage, disabled alerts or stale device token cannot block credit. The worker purges expired registrations each pass. Keep that cleanup running even when pausing enrollment. Stop push immediately by stopping the worker, unset the API flag for new registrations and remove outstanding device registrations under operator control. An in-flight or already delivered notification can outlive withdrawal. Revalidation on open protects the decision.
