import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import type { Database } from './schema.ts';

type Db = Kysely<Database>;

export const sessionTtlMs = 15 * 60_000;
/** Apple, Google and email sign-ins cannot be repeated silently, so their sessions last until sign-out or 30 days. */
export const signInSessionTtlMs = 30 * 24 * 3_600_000;
const uuidFormat = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const tokenFormat = /^mcs_[A-Za-z0-9_-]{43}$/;

export interface VerifiedIdentity {
  /** Who verified the sign-in: Core's API origin, or the Apple, Google or email-code issuer. */
  issuer: string;
  /** Core user ID, or a keyed digest of the provider account or email address shaped as a UUID. */
  subject: string;
}

export interface ConsumerSession {
  token: string;
  participantId: string;
  expiresAt: Date;
}

function digest(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

/** Returns the participant linked to a verified sign-in, creating one on first sign-in. */
export async function resolveParticipant(db: Db, identity: VerifiedIdentity): Promise<string> {
  if (!/^https?:\/\/[^/]+$/.test(identity.issuer) || !uuidFormat.test(identity.subject)) {
    throw new Error('Expected a verified issuer origin and subject');
  }
  const subject = identity.subject.toLowerCase();
  return db.transaction().execute(async tx => {
    await sql`SELECT pg_advisory_xact_lock(hashtextextended(${identity.issuer + ' ' + subject}, 0))`.execute(tx);
    const linked = await tx.selectFrom('participant_identities').select('participant_id')
      .where('issuer', '=', identity.issuer).where('subject', '=', subject).executeTakeFirst();
    if (linked) return linked.participant_id;
    const participantId = randomUUID();
    await tx.insertInto('participants').values({ id: participantId }).execute();
    await tx.insertInto('participant_identities').values({ participant_id: participantId, issuer: identity.issuer, subject }).execute();
    return participantId;
  });
}

export async function openSession(db: Db, participantId: string, ttlMs = sessionTtlMs): Promise<ConsumerSession> {
  const token = 'mcs_' + randomBytes(32).toString('base64url');
  const row = await db.insertInto('consumer_sessions').values({
    token_hash: digest(token), participant_id: participantId,
    expires_at: sql<Date>`clock_timestamp() + ${ttlMs + ' milliseconds'}::interval`,
  }).returning('expires_at').executeTakeFirstOrThrow();
  return { token, participantId, expiresAt: row.expires_at };
}

/** Resolves an unexpired session token to its participant, or null. */
export async function authenticateSession(db: Db, token: string): Promise<string | null> {
  if (!tokenFormat.test(token)) return null;
  const row = await db.selectFrom('consumer_sessions').select('participant_id')
    .where('token_hash', '=', digest(token)).where('expires_at', '>', sql<Date>`clock_timestamp()`)
    .executeTakeFirst();
  return row?.participant_id ?? null;
}

export async function closeSession(db: Db, token: string): Promise<void> {
  if (!tokenFormat.test(token)) return;
  await db.deleteFrom('consumer_sessions').where('token_hash', '=', digest(token)).execute();
}

export const emailCodeTtlMs = 10 * 60_000;
const emailCodeResendMs = 60_000;
const emailCodeAttempts = 5;
const digestFormat = /^[0-9a-f]{64}$/;

/**
 * Stores the one live code for an address. Returns false, storing nothing, when a code
 * for that address was issued less than a minute ago or the shared sender budget is full.
 */
export async function issueEmailCode(db: Db, emailDigest: string, codeDigest: string): Promise<boolean> {
  if (!digestFormat.test(emailDigest) || !digestFormat.test(codeDigest)) throw new Error('Expected keyed digests');
  return db.transaction().execute(async tx => {
    const expiresAt = sql<Date>`clock_timestamp() + ${emailCodeTtlMs + ' milliseconds'}::interval`;
    const row = await tx.insertInto('email_sign_in_codes')
      .values({ email_digest: emailDigest, code_digest: codeDigest, attempts_left: emailCodeAttempts, expires_at: expiresAt })
      .onConflict(oc => oc.column('email_digest').doUpdateSet({
        code_digest: codeDigest, attempts_left: emailCodeAttempts, sent_at: sql<Date>`clock_timestamp()`, expires_at: expiresAt,
      }).where('email_sign_in_codes.sent_at', '<=', sql<Date>`clock_timestamp() - ${emailCodeResendMs + ' milliseconds'}::interval`))
      .returning('email_digest').executeTakeFirst();
    if (!row) return false;
    const budget = await sql<{ allowed: boolean }>`SELECT reserve_sign_in_mail() AS allowed`.execute(tx);
    if (budget.rows[0]?.allowed) return true;
    // Roll back the tentative code, preserving any earlier usable code.
    throw new SenderBudgetExceeded();
  }).catch(error => {
    if (error instanceof SenderBudgetExceeded) return false;
    throw error;
  });
}

class SenderBudgetExceeded extends Error {}

/** Removes a code that could not be delivered, so the address is not held to the resend wait. */
export async function discardEmailCode(db: Db, emailDigest: string, codeDigest: string): Promise<void> {
  await db.deleteFrom('email_sign_in_codes').where('email_digest', '=', emailDigest).where('code_digest', '=', codeDigest).execute();
}

/** True once for the right code. A wrong code uses one of five attempts; a code works at most once. */
export async function redeemEmailCode(db: Db, emailDigest: string, codeDigest: string): Promise<boolean> {
  if (!digestFormat.test(emailDigest) || !digestFormat.test(codeDigest)) return false;
  return db.transaction().execute(async tx => {
    const live = await tx.selectFrom('email_sign_in_codes').select('code_digest').where('email_digest', '=', emailDigest)
      .where('expires_at', '>', sql<Date>`clock_timestamp()`).where('attempts_left', '>', 0).forUpdate().executeTakeFirst();
    if (!live) return false;
    if (live.code_digest !== codeDigest) {
      await tx.updateTable('email_sign_in_codes').set({ attempts_left: sql<number>`attempts_left - 1` })
        .where('email_digest', '=', emailDigest).execute();
      return false;
    }
    await tx.deleteFrom('email_sign_in_codes').where('email_digest', '=', emailDigest).execute();
    return true;
  });
}

export async function purgeExpiredSessions(db: Db): Promise<bigint> {
  const result = await db.deleteFrom('consumer_sessions').where('expires_at', '<=', sql<Date>`clock_timestamp()`)
    .executeTakeFirst();
  return result.numDeletedRows;
}

export interface CreditSummary {
  balanceCents: number;
  currency: 'USD';
  credits: { offerId: string; amountCents: number; recordedAt: Date }[];
}

export async function creditSummary(db: Db, participantId: string): Promise<CreditSummary> {
  const rows = await db.selectFrom('reward_transfers').select(['offer_id', 'amount_cents', 'recorded_at'])
    .where('credit_participant_id', '=', participantId).orderBy('recorded_at', 'desc').orderBy('offer_id').execute();
  return {
    balanceCents: rows.reduce((sum, row) => sum + row.amount_cents, 0),
    currency: 'USD',
    credits: rows.map(row => ({ offerId: row.offer_id, amountCents: row.amount_cents, recordedAt: row.recorded_at })),
  };
}
