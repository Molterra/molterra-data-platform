# Molterra home screen

## What competes for attention

In the default offline session, the old Services page had 12 actions across the entire scroll view. The five illustrated tiles included History and Privacy, both already in the tab bar. Find offers opened Inbox. Connect and Your sources opened the same editor. Study and Contribution reward both showed the same terms. Study permissions also led to Privacy.

The revised page has seven actions. The ticket opens Inbox, the bell opens Offer alerts, three rows launch tasks, and two footer links open the sample checkout and study terms. History and Privacy stay one tap away in the tab bar. Find offers is the one intentional repeat because the ticket can also show pending work.

Counts include every actionable control outside the four persistent tabs, with no pinned topics or linked sources. They measure layout density. We have not measured completion time or preference with participants.

## What informed the layout

This is a review of published product screens and guides. Personalized feeds and signed-in experiments can differ.

| Reference | Where it stays clear | Where it gets dense | Decision for Molterra |
| --- | --- | --- | --- |
| [Uber home](https://www.uber.com/us/en/u/redesigned-uber-app/) and [Services](https://www.uber.com/us/en/newsroom/were-redesigning-the-uber-app-just-for-you/) | The destination field gives the first tap a clear purpose. | Suggestions and the full services catalog introduce more choices. | Give the ticket priority. Leave connection settings inside Connect. |
| [Kalshi market discovery](https://help.kalshi.com/en/articles/13823842-finding-markets) and [mobile screen example](https://www.casino.org/ctf-img/vpd5gtrb1dbp/1xEB2pdiO504MpfMBa3QSZ/874d92c490bfc2e4d9b4df255ef3f820/Kalshi-partnerblurb-final.jpg) | Topic tabs and Trending narrow a feed of similarly arranged markets. | Prices, choices and volume reward comparison, but several unrelated controls per row would be hard to scan. | Repeat the same icon, title, subtitle and chevron alignment for three tasks. Keep offer details in Inbox. |
| [Apple Wallet](https://support.apple.com/guide/iphone/set-up-cards-and-passes-iph9b7f53382/ios) | One card is at the front. The owner controls the order. | A large collection needs browsing and organization. | Keep the offer at the front and show shopping favorites only after a participant pins them. |

## Verify in the simulator

1. Open Services with `--offline-study --skip-onboarding`. Confirm the ticket leads to Inbox, the bell opens Offer alerts and the study terms are accessible before trying a sample.
2. Use **Sample checkout → Connect sample source**. Return to Services to see the pending sample. Disconnect the source and verify that the pending message goes away.
3. Open **Connect**, pin a shopping topic and tap **Done**. Check that the topic opens its shopping chat. Pinning does not authorize sharing.
4. Increase text size and check that the ticket and service rows wrap without covering controls. At accessibility sizes, the ticket drops its decorative stub and footer actions stack.

The ticket uses existing local and account state. It makes no network request of its own. It names a single receipt, store checkout or pending sample and shows an item count for multiple entries. The default message makes no assertion about account balance or offer availability.
