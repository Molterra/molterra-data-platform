import { demoCurrentUrl, isDemoQuote, type Decision, type DemoQuote } from '../../packages/contracts/demo';

export const useSimulatorApi = process.env.EXPO_PUBLIC_DEMO_MODE === 'database';

export async function requestQuote(action?: { decision: Decision; offerId: string }): Promise<DemoQuote> {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 5000);
  try {
    let response = action
      ? await fetch(demoCurrentUrl + '/decision', {
        method: 'POST', signal: controller.signal,
        headers: { 'Content-Type': 'application/json', 'If-Match': '"' + action.offerId + '"' },
        body: JSON.stringify({ decision: action.decision }),
      })
      : await fetch(demoCurrentUrl, { signal: controller.signal });
    // A rejected precondition belongs to the old quote. Refresh the inbox without replaying the decision.
    if (action && response.status === 412) response = await fetch(demoCurrentUrl, { signal: controller.signal });
    if (!response.ok) throw new Error('The simulator API could not complete this request.');
    const quote: unknown = await response.json();
    if (!isDemoQuote(quote)) throw new Error('The simulator API returned an unfamiliar offer.');
    return quote;
  } finally {
    clearTimeout(timeout);
  }
}
