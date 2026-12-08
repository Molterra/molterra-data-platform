# Incentives beyond money

Why would someone keep contributing once the novelty of a small cash reward wears off? This note lists the reasons people might use Molterra beyond money, and what each one does to the data. Every incentive changes who joins or how they behave. The goal is to keep people coming back without changing what they buy.

Status: proposal for discussion (December 2026). Nothing here is built. Examples are illustrative, and the effect ratings are our judgement, not measurements.

## The rule

**Reward people for telling us, never for buying.** An incentive is safe when it pays off the same whether the participant bought, skipped, or bought elsewhere. It is risky when it pays off more for more purchases, for particular purchases, or for purchases at an enrolled merchant. See [EC-06](../edge-cases.md#ec-06) (the reward nudges a purchase) and [EC-26](../edge-cases.md#ec-26) (people change their routine to trigger offers).

The founding materials make the same point. Repeated prompts can lead someone to "make a purchase merely to preserve a streak", and a report should describe the incentive and frequency that could have influenced an observation. (*Consumer exploitation*, p5)

## Options

| Incentive | Example | Effect on the data | Verdict |
| --- | --- | --- | --- |
| A mirror on your own habits | "You bought coffee 4 times this month, 3 of them store brand." Built from the categories a participant has shared. | Medium. Showing people their own patterns is a known way to change behaviour, so measure it. Showing amounts or savings would need data we do not store (see below). | Build first, and measure |
| Hearing what your answers changed | "Your answers helped a brand decide on its oat milk pricing." A short readout after each study. | Low. A reason to take part that isn't money. Keep readouts general so they don't cue future answers. | Build first |
| Data dividend | A share of revenue whenever a participant's data goes into a sold study. One review reports Pogo advertising 10%. | Low to medium. It supports a fairness message, but if it is paid per study it still rewards volume and qualifying. | Consider for the message |
| Streaks | A weekly check-in streak. | Medium. Safe only if it counts reporting, including "I didn't buy anything". Counting purchases invites EC-26. | Only on reporting |
| Habit goals | "Eat out less this month", tracked from contributions. | High. Goal-setters change what they buy on purpose. | Separate opt-in product; tag goal-setters as their own group |
| Social comparison | "Households like yours bought coffee out twice a week." | Medium. Anonymous group comparisons are fine. Feeds between friends reveal purchases and create referral clusters ([EC-04](../edge-cases.md#ec-04)). | Anonymous groups only |
| Sweepstakes or mystery bonuses | "Every contribution is an entry to win $500." | High. Attracts prize-seekers ([EC-05](../edge-cases.md#ec-05)) and rewards volume. Sweepstakes need official rules and a free way to enter. Apple's App Review §5.3 requires contests to be sponsored by the developer, with official rules, and real-money gaming to be licensed. | Avoid |
| Merchant perks | "10% off your next visit." | High. Pulls people back to the enrolled merchant, which inflates its numbers. | Avoid; pay out through a neutral channel |
| Give to charity | Donate earnings to a chosen cause. | Low. | Easy add-on |

**Amounts.** Molterra stores no purchase amounts ([square-intake.md](../square-intake.md), [product overview](overview.md#what-we-are-not-building)). Mirrors and comparisons in money terms ("you saved $11", "you spend $X a week") would need amounts or item lines as new consented fields, and a privacy decision. Until then, use category counts.

## Comparable app: Pogo

Pogo pays points for linking a card and sharing transaction data, scanning receipts, taking surveys, hitting milestones in third-party mobile games and referring friends. Points cash out through PayPal or Venmo, at about 5,000 points for $5. One review reports a "data dividend" of 10% of what Pogo earns when a user's data is used; we have not verified this on Pogo's own pages. Reviewers describe small payouts and occasional crediting delays. Pogo's website now presents it as AI-powered consumer research, so it is a closer comparison than a rewards app.

What to borrow: the data-dividend message, if we can make it true and simple, and receipts as a contribution route. What to avoid: a high or slow cash-out ([EC-16](../edge-cases.md#ec-16)), and reading a user's whole inbox to find receipts. Gmail API data cannot be sold, including data derived from it, under Google's Limited Use policy.

## Recommendation

1. Start with study readouts and a category-based habit mirror. Measure whether the mirror changes what people buy.
2. Add streaks only if they count reporting.
3. Keep habit goals as a separate, opt-in product. Keep goal-setters out of buyer studies of purchase frequency, or report them separately.
4. Avoid sweepstakes, mystery rewards and merchant perks.
5. Measure each incentive's effect on offer frequency and repeat participation. This depends on [EC-11](../edge-cases.md#ec-11): today there is no way to measure repeat participation.

## Open questions

- Is a habit-goal product worth building for its own sake, given it cannot feed frequency studies?
- Who writes the study readouts, and how soon after a study can we share them without revealing the buyer's confidential question?
- Do California's financial-incentive notice rules cover a data dividend, merchant perks or sweepstakes entries? This is part of OPEN-07 in the [privacy register](../privacy-security-register.md).

## Sources

- [Pogo on the App Store](https://apps.apple.com/us/app/-/id1509325230)
- [MoneyPantry: Pogo review](https://moneypantry.com/pogo-app-review) (cash-out threshold and channels)
- [Side Hustle Nation: Pogo review](https://www.sidehustlenation.com/pogo-app-review/) (reported data dividend)
- [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) (§5.3 gaming, gambling and lotteries)
- [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy)
- Founding materials: *Consumer exploitation – Consent, compensation and recourse* (p3 on paying for a particular answer; p5 on streaks and disclosing incentives to buyers).
