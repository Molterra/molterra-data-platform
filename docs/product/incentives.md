# Incentives beyond money

Why would someone keep contributing once the novelty of a small cash reward wears off? This note lists the reasons people might use Molterra beyond money, and what each one does to the data. Every incentive changes who joins or how they behave. The goal is to keep people coming back without changing what they buy.

Status: proposal for discussion (December 2026). Nothing here is built. Examples are illustrative.

## The rule

**Reward people for telling us, never for buying.** An incentive is safe when it pays off the same whether the participant bought, skipped, or bought elsewhere. It is risky when it pays off more for more purchases, particular purchases, or purchases at an enrolled merchant. See [EC-06](../edge-cases.md#ec-06) (the reward nudges a purchase) and [EC-26](../edge-cases.md#ec-26) (people change their routine to trigger offers).

## Options

| Incentive | Example | Effect on the data | Verdict |
| --- | --- | --- | --- |
| A mirror on your own habits | "You switched to store-brand coffee 4 times this month and saved $11." The participant's own story, shown back to them. | Low. Seeing a pattern may nudge behaviour slightly. | Build first |
| Hearing what your answers changed | "Your answers helped a brand decide to keep its oat milk price." A short readout after each study. | Lowest. A reason to take part that isn't money, and it supports trust. | Build first |
| Data dividend | A share of revenue whenever a participant's data goes into a sold study, as Pogo advertises (10%). | Low. Reinforces fairness and transparency. | Consider for the message |
| Streaks | A weekly check-in streak. | Medium. Safe only if it counts reporting, including "I didn't buy anything". Counting purchases invites EC-26. | Only on reporting |
| Habit goals | "Eat out less this month", tracked from contributions. | High. Goal-setters change what they buy on purpose. | Separate product; tag goal-setters as their own cohort |
| Social comparison | "Households like yours spend $X a week on groceries." | Medium. Anonymous group comparisons are fine. Feeds between friends reveal purchases and create referral clusters ([EC-04](../edge-cases.md#ec-04)). | Anonymous groups only |
| Sweepstakes or mystery bonuses | "Every contribution is an entry to win $500." | High. Attracts prize-seekers ([EC-05](../edge-cases.md#ec-05)) and rewards volume. Sweepstakes need official rules and a free way to enter, and Apple's App Review §5.3 sets conditions for contests and real-money gaming. | Avoid |
| Merchant perks | "10% off your next visit." | High. Pulls people back to the enrolled merchant, which inflates its numbers. | Avoid; pay out on a neutral rail |
| Give to charity | Donate earnings to a chosen cause. | Low. | Easy add-on |

## Comparable app: Pogo

Pogo pays points for linking a card and sharing transaction data, scanning receipts, taking surveys, trying mobile games and referring friends. It advertises a "data dividend" of 10% of what it earns when a user's data is used, and pays out in gift cards or cash once a points threshold is reached. Reviewers describe the payouts as small and cash-out as slow. It is not gambling: the "games" are paid offers to install and play third-party games.

What to borrow: the data-dividend message, and receipts as a contribution route. What to avoid: slow or high-threshold cash-out ([EC-16](../edge-cases.md#ec-16)), and reading a user's whole inbox to find receipts. Gmail API data cannot be sold, including data derived from it, under Google's Limited Use policy.

## Recommendation

1. Start with the habit mirror and study readouts. Both give people a reason to stay without changing what they buy.
2. Add streaks only if they count reporting.
3. Keep habit goals as a separate, opt-in product, and keep its participants out of buyer studies of purchase frequency, or report them separately.
4. Avoid sweepstakes, mystery rewards and merchant perks.
5. Measure each incentive's effect: compare purchase frequency and basket size before and after a participant adopts it.

## Open questions

- Is a habit-goal product worth building for its own sake, given it cannot feed frequency studies?
- Who writes the study readouts, and how soon after a study can we share them without revealing the buyer's confidential question?
- Do California's financial-incentive notice rules apply to non-cash incentives such as a data dividend? This is part of OPEN-07 in the [privacy register](../privacy-security-register.md).

## Sources

- [Pogo on the App Store](https://apps.apple.com/us/app/-/id1509325230)
- [Side Hustle Nation: Pogo review](https://www.sidehustlenation.com/pogo-app-review/)
- [MoneyPantry: Pogo review](https://moneypantry.com/pogo-app-review)
- [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) (§5.3 gaming, gambling and lotteries; check the current text)
- [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy)
- Founding materials: *Consumer exploitation – Consent, compensation and recourse* (paying for a particular answer encourages buying something people would otherwise skip); *Consumer Strategy* (Prolific's research community and referral rules).
