import { assertFoundrySyncEvent, type FoundrySyncEvent } from './contracts.ts';

export type FoundryDeliveryReason =
  | 'invalid_event'
  | 'invalid_config'
  | 'http_rejected'
  | 'http_transient'
  | 'network_error';

export class FoundryDeliveryError extends Error {
  readonly reason: FoundryDeliveryReason;
  readonly status?: number;

  constructor(reason: FoundryDeliveryReason, message: string, status?: number) {
    super(message);
    this.name = 'FoundryDeliveryError';
    this.reason = reason;
    this.status = status;
  }
}

export interface FoundryStreamConfig {
  origin: string;
  token: string;
  datasetRid: string;
  branch?: string;
  timeoutMs?: number;
  allowLoopbackHttp?: boolean;
}

export type FoundrySender = (event: FoundrySyncEvent) => Promise<void>;

function validateOrigin(raw: string, allowLoopbackHttp: boolean): string {
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    throw new FoundryDeliveryError('invalid_config', 'Invalid Foundry origin URL.');
  }
  const isLoopback = url.hostname === '127.0.0.1' || url.hostname === 'localhost';
  if (url.protocol !== 'https:' && !(allowLoopbackHttp && url.protocol === 'http:' && isLoopback)) {
    throw new FoundryDeliveryError('invalid_config', 'Foundry origin must use HTTPS.');
  }
  if (url.username || url.password || url.pathname !== '/' || url.search || url.hash) {
    throw new FoundryDeliveryError('invalid_config', 'Foundry origin must not include credentials, path or query.');
  }
  return url.origin;
}

function validateSegment(value: string, label: string): string {
  const trimmed = value.trim();
  if (!trimmed || trimmed === '.' || trimmed === '..' || /[\r\n\0]/.test(trimmed)) {
    throw new FoundryDeliveryError('invalid_config', `Invalid Foundry ${label}.`);
  }
  return encodeURIComponent(trimmed);
}

/** Publishes allowlisted events to Palantir Foundry Streams v2 (`publishRecord`). */
export function createFoundryStreamSender(
  config: FoundryStreamConfig,
  request: typeof fetch = fetch,
): FoundrySender {
  const origin = validateOrigin(config.origin, Boolean(config.allowLoopbackHttp));
  const token = config.token.trim();
  if (!token) throw new FoundryDeliveryError('invalid_config', 'Missing Foundry sync bearer token.');
  const dataset = validateSegment(config.datasetRid, 'stream dataset RID');
  const branch = validateSegment(config.branch ?? 'master', 'stream branch');
  const timeoutMs = config.timeoutMs ?? 15_000;
  if (!Number.isSafeInteger(timeoutMs) || timeoutMs < 100 || timeoutMs > 120_000) {
    throw new FoundryDeliveryError('invalid_config', 'Invalid Foundry stream timeout.');
  }
  const endpoint = `${origin}/api/v2/highScale/streams/datasets/${dataset}/streams/${branch}/publishRecord`;

  return async (event: FoundrySyncEvent) => {
    try {
      assertFoundrySyncEvent(event);
    } catch {
      throw new FoundryDeliveryError('invalid_event', 'Foundry sync event failed allowlist validation.');
    }

    let response: Response;
    try {
      response = await request(endpoint, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        redirect: 'error',
        signal: AbortSignal.timeout(timeoutMs),
        body: JSON.stringify({ record: event }),
      });
    } catch {
      throw new FoundryDeliveryError('network_error', 'Foundry stream request failed.');
    }

    if (response.ok) return;
    const isTransient = response.status === 408 || response.status === 425 || response.status === 429 || response.status >= 500;
    throw new FoundryDeliveryError(
      isTransient ? 'http_transient' : 'http_rejected',
      `Foundry stream publish failed (HTTP ${response.status}).`,
      response.status,
    );
  };
}

export function foundryStreamSenderFromEnv(
  env: NodeJS.ProcessEnv = process.env,
  request: typeof fetch = fetch,
): FoundrySender {
  const origin = env.FOUNDRY_ORIGIN?.trim() || 'https://molterra.palantirfoundry.com';
  const token = env.FOUNDRY_SYNC_TOKEN?.trim() || '';
  const datasetRid = env.FOUNDRY_STREAM_DATASET_RID?.trim() || '';
  const branch = env.FOUNDRY_STREAM_BRANCH?.trim() || 'master';
  return createFoundryStreamSender({ origin, token, datasetRid, branch }, request);
}
