import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import type { Database } from './schema.ts';

type Db = Kysely<Database>;

export const sessionTtlMs = 15 * 60_000;
const uuidFormat = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const tokenFormat = /^mcs_[A-Za-z0-9_-]{43}$/;

export interface VerifiedIdentity {
  /** Origin of the Core API that verified the sign-in, e.g. https://api.molterra.co. */
  issuer: string;
  /** Core user ID. */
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

/** Returns the participant linked to a verified Core account, creating one on first sign-in. */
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

export async function openSession(db: Db, participantId: string): Promise<ConsumerSession> {
  const token = 'mcs_' + randomBytes(32).toString('base64url');
  const row = await db.insertInto('consumer_sessions').values({
    token_hash: digest(token), participant_id: participantId,
    expires_at: sql<Date>`clock_timestamp() + ${sessionTtlMs + ' milliseconds'}::interval`,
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
