export const analyticsEventsV1 = ['offer_created', 'offer_accepted', 'offer_declined', 'reward_credited'] as const;
export type AnalyticsEvent = typeof analyticsEventsV1[number];
