export const pilotTerms = {
  version: 'purchase-category-v1',
  recipient: 'Molterra',
  purpose: 'First-party purchase category research',
  retentionDays: 30,
  fields: ['purchase_category'] as ['purchase_category'],
};

export const pilotRewardCents = 25;
export const demoRewardCents = pilotRewardCents;
export const demoCategory = 'groceries';
export const demoHttpHost = '127.0.0.1';
export const demoHttpPort = 4319;
export const demoCurrentUrl = `http://${demoHttpHost}:${demoHttpPort}/demo/current`;
export type Decision = 'accept' | 'decline';
export type OfferStatus = 'pending' | 'accepted' | 'declined' | 'expired' | 'withdrawn';

export interface DemoQuote {
  offerId: string;
  status: OfferStatus;
  rewardCents: number;
  currency: 'USD';
  expiresAt: string;
  terms: typeof pilotTerms;
}

export function previewQuote(now: number): DemoQuote {
  return {
    offerId: '00000000-0000-4000-8000-000000000001', status: 'pending', rewardCents: demoRewardCents, currency: 'USD',
    expiresAt: new Date(now + 24 * 60 * 60 * 1000).toISOString(), terms: pilotTerms,
  };
}

export function isDemoQuote(value: unknown): value is DemoQuote {
  if (!value || typeof value !== 'object') return false;
  const quote = value as Partial<DemoQuote>;
  return typeof quote.offerId === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(quote.offerId) &&
    ['pending', 'accepted', 'declined', 'expired', 'withdrawn'].includes(quote.status ?? '') &&
    quote.currency === 'USD' && quote.rewardCents === demoRewardCents &&
    typeof quote.expiresAt === 'string' && Number.isFinite(Date.parse(quote.expiresAt)) &&
    quote.terms?.version === pilotTerms.version && quote.terms.recipient === pilotTerms.recipient &&
    quote.terms.purpose === pilotTerms.purpose && quote.terms.retentionDays === pilotTerms.retentionDays &&
    Array.isArray(quote.terms.fields) && quote.terms.fields.length === 1 && quote.terms.fields[0] === 'purchase_category';
}
