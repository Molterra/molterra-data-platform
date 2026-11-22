import { analyticsEventsV1, type AnalyticsEvent } from '../contracts/analytics.ts';

export interface CaptureEvent {
  id: string;
  analytics_id: string;
  event: AnalyticsEvent;
  occurred_at: Date;
}

const names = new Set<AnalyticsEvent>(analyticsEventsV1);
const randomId = /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/i;

export class AnalyticsDeliveryError extends Error {
  readonly reason: 'invalid_event' | 'http_rejected' | 'http_transient';
  readonly status?: number;

  constructor(reason: AnalyticsDeliveryError['reason'], status?: number) {
    super(reason);
    this.reason = reason;
    this.status = status;
  }
}

/** Adapted from Molterra Core productDiagnostics: construct a closed, content-free payload. */
export function capturePayload(row: CaptureEvent) {
  if (!names.has(row.event) || !randomId.test(row.id) || !randomId.test(row.analytics_id)
      || !(row.occurred_at instanceof Date) || !Number.isFinite(row.occurred_at.getTime())) {
    throw new AnalyticsDeliveryError('invalid_event');
  }
  return {
    uuid: row.id,
    event: row.event,
    timestamp: row.occurred_at.toISOString(),
    properties: {
      distinct_id: row.analytics_id,
      $process_person_profile: false,
      $geoip_disable: true,
      $ip: '0.0.0.0',
      schema_version: 1,
    },
  };
}

export function posthogSender(ingestKey: string, send: typeof fetch = fetch) {
  if (!ingestKey.startsWith('phc_')) throw new Error('Set the consumer project ingestion key.');
  return async (row: CaptureEvent) => {
    const response = await send('https://us.i.posthog.com/i/v0/e/', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      redirect: 'error',
      signal: AbortSignal.timeout(3000),
      body: JSON.stringify({ api_key: ingestKey, ...capturePayload(row) }),
    });
    if (!response.ok) {
      const status = response.status;
      const transient = [408, 425, 429].includes(status) || status >= 500;
      throw new AnalyticsDeliveryError(transient ? 'http_transient' : 'http_rejected', status);
    }
  };
}
