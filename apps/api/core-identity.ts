import type { VerifiedIdentity } from '../../packages/db/index.ts';

export const defaultCoreApiUrl = 'https://api.molterra.co';
const uuidFormat = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const loopback = ['127.0.0.1', 'localhost', '[::1]'];

export type CoreVerification = { ok: true; identity: VerifiedIdentity } | { ok: false; reason: 'rejected' | 'unavailable' };
export type CoreVerifier = (accessToken: string) => Promise<CoreVerification>;

/** Core's API origin. HTTPS is required except for a loopback stand-in used in tests. */
export function coreApiOrigin(value: string | undefined): string {
  const invalid = () => new Error('CORE_API_URL must be an https origin (or http on loopback for local tests).');
  let url: URL;
  try { url = new URL(value || defaultCoreApiUrl); } catch { throw invalid(); }
  if (url.username || url.password || url.search || url.hash || url.pathname !== '/') throw invalid();
  if (url.protocol !== 'https:' && !(url.protocol === 'http:' && loopback.includes(url.hostname))) throw invalid();
  return url.origin;
}

/**
 * Verifies a Core access token by asking Core who it belongs to. Core checks the
 * signature, expiry, workspace membership and session revocation itself, so this
 * service needs neither Core's signing secret nor its database. The token is used
 * for this one request and is never stored or logged.
 */
export function coreVerifier(origin: string, timeoutMs = 5_000): CoreVerifier {
  return async accessToken => {
    let response: Response;
    try {
      response = await fetch(origin + '/me', {
        headers: { Authorization: 'Bearer ' + accessToken, Accept: 'application/json' },
        redirect: 'error', signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      return { ok: false, reason: 'unavailable' };
    }
    if (response.status === 401 || response.status === 403) {
      await response.body?.cancel();
      return { ok: false, reason: 'rejected' };
    }
    if (response.status !== 200) {
      await response.body?.cancel();
      return { ok: false, reason: 'unavailable' };
    }
    let body: unknown;
    try { body = await response.json(); } catch { return { ok: false, reason: 'unavailable' }; }
    const id = (body as { user?: { id?: unknown } } | null)?.user?.id;
    if (typeof id !== 'string' || !uuidFormat.test(id)) return { ok: false, reason: 'unavailable' };
    return { ok: true, identity: { issuer: origin, subject: id.toLowerCase() } };
  };
}
