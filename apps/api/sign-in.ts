import { createHmac, createPublicKey, randomInt, verify } from 'node:crypto';
import type { KeyObject } from 'node:crypto';
import type { VerifiedIdentity } from '../../packages/db/index.ts';

export const appleIssuer = 'https://appleid.apple.com';
export const googleIssuer = 'https://accounts.google.com';
/** Names the email-code method in participant_identities; it is a label, not a host that is ever called. */
export const emailIssuer = 'https://email.sign-in.invalid';

export type TokenVerification = { ok: true; subject: string; nonce?: string } | { ok: false; reason: 'rejected' | 'unavailable' };
export type TokenVerifier = (token: string) => Promise<TokenVerification>;
/** Delivers a sign-in code. Resolves false when the provider did not accept it. */
export type CodeSender = (email: string, code: string) => Promise<boolean>;

export interface SignIn {
  /** Keys every stored digest, so the database holds no provider account ID, address or code. */
  digestKey: string;
  apple?: TokenVerifier;
  google?: TokenVerifier;
  sendCode?: CodeSender;
}

export class SignInConfigError extends Error {}

type Jwk = { kty?: unknown; kid?: unknown; [name: string]: unknown };
type KeyFetcher = () => Promise<Jwk[] | null>;

function jwksFetcher(url: string, timeoutMs = 5_000): KeyFetcher {
  return async () => {
    try {
      const response = await fetch(url, { headers: { Accept: 'application/json' }, redirect: 'error', signal: AbortSignal.timeout(timeoutMs) });
      if (response.status !== 200) {
        await response.body?.cancel();
        return null;
      }
      const keys = (await response.json() as { keys?: unknown } | null)?.keys;
      return Array.isArray(keys) ? keys as Jwk[] : null;
    } catch {
      return null;
    }
  };
}

function decodePart(part: string): Record<string, unknown> | null {
  try {
    const value: unknown = JSON.parse(Buffer.from(part, 'base64url').toString('utf8'));
    return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : null;
  } catch {
    return null;
  }
}

export interface OidcOptions {
  issuers: string[];
  audiences: string[];
  fetchKeys: KeyFetcher;
  now?: () => number;
}

const keyRefreshMs = 60_000;
const keyMaxAgeMs = 3_600_000;
const clockSkewSeconds = 60;

/**
 * Verifies an RS256 ID token against the provider's published signing keys and checks
 * issuer, audience and expiry. The token is used for this one check and is never stored or logged.
 */
export function oidcVerifier({ issuers, audiences, fetchKeys, now = Date.now }: OidcOptions): TokenVerifier {
  let keys = new Map<string, KeyObject>();
  let fetchedAt = -Infinity;
  let flight: Promise<boolean> | undefined;
  let retryAfter = -Infinity;
  const refresh = async () => {
    const fetched = await fetchKeys().catch(() => null);
    if (!fetched) {
      retryAfter = now() + 5_000;
      return false;
    }
    const next = new Map<string, KeyObject>();
    for (const jwk of fetched) {
      if (!jwk || jwk.kty !== 'RSA' || typeof jwk.kid !== 'string') continue;
      try { next.set(jwk.kid, createPublicKey({ key: jwk as never, format: 'jwk' })); } catch { /* skip a malformed key */ }
    }
    keys = next;
    fetchedAt = now();
    return true;
  };
  const signingKey = async (kid: string): Promise<KeyObject | 'unavailable' | undefined> => {
    // Coalesce refreshes per issuer, including unknown key IDs and outages.
    const age = now() - fetchedAt;
    if (age >= keyMaxAgeMs || (!keys.has(kid) && age >= keyRefreshMs)) {
      if (now() < retryAfter) return 'unavailable';
      flight ??= refresh().finally(() => { flight = undefined; });
      if (!await flight) return 'unavailable';
    }
    return keys.get(kid);
  };
  return async token => {
    const parts = token.split('.');
    if (parts.length !== 3 || !parts.every(part => /^[A-Za-z0-9_-]+$/.test(part))) return { ok: false, reason: 'rejected' };
    const header = decodePart(parts[0]!);
    const claims = decodePart(parts[1]!);
    if (!header || !claims || header.alg !== 'RS256' || typeof header.kid !== 'string') return { ok: false, reason: 'rejected' };
    const key = await signingKey(header.kid);
    if (key === 'unavailable') return { ok: false, reason: 'unavailable' };
    if (!key || !verify('RSA-SHA256', Buffer.from(parts[0] + '.' + parts[1]), key, Buffer.from(parts[2]!, 'base64url'))) {
      return { ok: false, reason: 'rejected' };
    }
    const seconds = now() / 1000;
    const { iss, aud, exp, iat, sub } = claims;
    if (typeof iss !== 'string' || !issuers.includes(iss) || typeof aud !== 'string' || !audiences.includes(aud)
      || typeof exp !== 'number' || !Number.isFinite(exp) || exp <= seconds || typeof iat !== 'number' || !Number.isFinite(iat)
      || iat > seconds + clockSkewSeconds || (iss === appleIssuer && iat <= seconds - 600)
      || typeof sub !== 'string' || sub.length < 1 || sub.length > 255) {
      return { ok: false, reason: 'rejected' };
    }
    return { ok: true, subject: sub, ...(typeof claims.nonce === 'string' ? { nonce: claims.nonce } : {}) };
  };
}

export const appleVerifier = (bundleId: string): TokenVerifier =>
  oidcVerifier({ issuers: [appleIssuer], audiences: [bundleId], fetchKeys: jwksFetcher('https://appleid.apple.com/auth/keys') });

export const googleVerifier = (clientIds: string[]): TokenVerifier => oidcVerifier({
  issuers: [googleIssuer, 'accounts.google.com'], audiences: clientIds,
  fetchKeys: jwksFetcher('https://www.googleapis.com/oauth2/v3/certs'),
});

/** Lower-cased address, or null when it is not a plausible single address. */
export function normalizeEmail(value: string): string | null {
  const email = value.trim().toLowerCase();
  return email.length <= 254 && /^[^\s@,;<>"]{1,64}@[^\s@,;<>"]+\.[^\s@,;<>".]{2,}$/.test(email) ? email : null;
}

export function newCode(): string {
  return String(randomInt(0, 1_000_000)).padStart(6, '0');
}

function keyed(key: string, parts: string[]): string {
  return createHmac('sha256', key).update(parts.join('\0')).digest('hex');
}

export const emailDigest = (key: string, email: string): string => keyed(key, ['email', email]);
export const codeDigest = (key: string, email: string, code: string): string => keyed(key, ['code', email, code]);

/**
 * The stored identity for a sign-in. The subject is a keyed digest shaped as a UUID, so the
 * provider's account ID or the email address cannot be read back from the database.
 */
export function signInIdentity(key: string, issuer: string, value: string): VerifiedIdentity {
  const hex = keyed(key, ['identity', issuer, value]);
  return { issuer, subject: [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20, 32)].join('-') };
}

export function resendSender(apiKey: string, from: string, base = 'https://api.resend.com', timeoutMs = 5_000): CodeSender {
  return async (email, code) => {
    try {
      const response = await fetch(base + '/emails', {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(timeoutMs),
        headers: { Authorization: 'Bearer ' + apiKey, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          from, to: [email], subject: 'Your Molterra sign-in code',
          text: `Your Molterra sign-in code is ${code}. It expires in 10 minutes. If you did not ask for it, ignore this email.`,
        }),
      });
      await response.body?.cancel();
      return response.ok;
    } catch {
      return false;
    }
  };
}

/** A method is on only when its settings are present. With none set, the sign-in routes answer 404. */
export function signInFromEnv(env: Record<string, string | undefined>): SignIn | undefined {
  const apple = env.APPLE_BUNDLE_ID?.trim();
  const google = (env.GOOGLE_CLIENT_IDS ?? '').split(',').map(id => id.trim()).filter(Boolean);
  const resendKey = env.RESEND_API_KEY?.trim();
  const from = env.EMAIL_FROM?.trim();
  if (Boolean(resendKey) !== Boolean(from)) throw new SignInConfigError('Set RESEND_API_KEY and EMAIL_FROM together.');
  if (!apple && !google.length && !resendKey) return undefined;
  if (env.CONSUMER_NATIVE_SIGN_IN !== 'pilot' || env.NODE_ENV === 'production' ||
      !['127.0.0.1', '::1'].includes(env.HOST || '127.0.0.1')) {
    throw new SignInConfigError('Native sign-in requires a local pilot. Use verified Core sign-in for deployments.');
  }
  const digestKey = env.SIGN_IN_DIGEST_KEY ?? '';
  if (digestKey.length < 32) throw new SignInConfigError('SIGN_IN_DIGEST_KEY must be at least 32 characters.');
  const base = env.RESEND_API_BASE?.trim() || undefined;
  if (base && !/^https:\/\/[^/]+$/.test(base) && !/^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(base)) {
    throw new SignInConfigError('RESEND_API_BASE must be an https origin (or http on loopback for local tests).');
  }
  return {
    digestKey,
    ...(apple ? { apple: appleVerifier(apple) } : {}),
    ...(google.length ? { google: googleVerifier(google) } : {}),
    ...(resendKey && from ? { sendCode: resendSender(resendKey, from, base) } : {}),
  };
}
