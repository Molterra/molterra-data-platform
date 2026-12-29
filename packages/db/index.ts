import { randomUUID } from 'node:crypto';
import { pilotTerms } from '../contracts/demo.ts';
import { sql } from 'kysely';
import type { Kysely, Selectable, Transaction } from 'kysely';
import type { AnalyticsEvent, Database, PurchaseCategory } from './schema.ts';
import { sweepRetention } from './governance.ts';

export { openDatabase } from './schema.ts';
export { databaseRoles, migrate } from './migrations.ts';
export {
  authenticateSession, closeSession, creditSummary, discardEmailCode, emailCodeTtlMs, issueEmailCode, openSession,
  purgeExpiredSessions, redeemEmailCode, resolveParticipant, sessionTtlMs, signInSessionTtlMs,
} from './participants.ts';
export type { ConsumerSession, CreditSummary, VerifiedIdentity } from './participants.ts';
export type { AnalyticsEvent, ContributionAccessPurpose, Database, PurchaseCategory } from './schema.ts';
export { eraseParticipant, readContributions, retentionAlerts, retentionStatus, sweepExpiredSessions, sweepExpiredSignInCodes, sweepRetention, sweepSourceDeliveries } from './governance.ts';
export type { Erasure, RetentionStatus, RetentionSweep } from './governance.ts';

export interface Offer {
  id: string;
  participantId: string;
  analyticsId: string;
  status: 'pending' | 'accepted' | 'declined' | 'expired' | 'withdrawn';
  rewardCents: number;
  currency: 'USD';
  expiresAt: Date;
  terms: {
    version: string;
    recipient: string;
    purpose: string;
    retentionDays: number;
    fields: ['purchase_category'];
  };
}

export interface CreateOffer {
  participantId: string;
  sourceEventId: string;
  rewardCents: number;
  expiresAt: Date;
}

export type OfferDecision = { participantId: string; offerId: string } & (
  | { decision: 'accept'; category: PurchaseCategory }
  | { decision: 'decline' }
);

export class StoreError extends Error {
  readonly code: 'invalid_input' | 'not_found' | 'conflict' | 'expired' | 'withdrawn';

  constructor(code: StoreError['code'], message: string) {
    super(message);
    this.name = 'StoreError';
    this.code = code;
  }
}

const purchaseCategories = new Set<PurchaseCategory>(['groceries', 'transport', 'dining', 'other']);
const uuidFormat = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function uuid(value: string): string {
  if (typeof value !== 'string' || !uuidFormat.test(value)) {
    throw new StoreError('invalid_input', 'Expected a UUID');
  }
  return value.toLowerCase();
}

export type Tx = Transaction<Database>;
type Db = Kysely<Database>;
type StoredOffer = Selectable<Database['offers']>;

async function now(db: Db): Promise<Date> {
  const { instant } = await db.selectNoFrom(sql<Date>`clock_timestamp()`.as('instant')).executeTakeFirstOrThrow();
  return instant;
}

export async function lockParticipant(tx: Tx, id: string, create: boolean): Promise<boolean> {
  if (create) {
    await tx.insertInto('participants').values({ id })
      .onConflict(conflict => conflict.column('id').doNothing()).execute();
  }
  const participant = await tx.selectFrom('participants').select('analytics_enabled')
    .where('id', '=', id).forUpdate().executeTakeFirst();
  if (!participant) throw new StoreError('not_found', 'Offer unavailable');
  const erased = await tx.selectFrom('participant_erasures').select('participant_id')
    .where('participant_id', '=', id).executeTakeFirst();
  if (erased) throw new StoreError('not_found', 'Offer unavailable');
  return participant.analytics_enabled;
}

export async function setAnalyticsConsent(db: Db, participantId: string, enabled: boolean): Promise<void> {
  const id = uuid(participantId);
  if (typeof enabled !== 'boolean') throw new StoreError('invalid_input', 'Expected a consent choice');
  await db.transaction().execute(async tx => {
    await lockParticipant(tx, id, true);
    await tx.updateTable('participants').set({ analytics_enabled: enabled }).where('id', '=', id).execute();
    if (!enabled) {
      await tx.deleteFrom('analytics_outbox').where('participant_id', '=', id).where('sent_at', 'is', null).execute();
    }
  });
}

async function enqueue(tx: Tx, offer: StoredOffer, events: AnalyticsEvent[]): Promise<void> {
  await tx.insertInto('analytics_outbox').values(events.map(event => ({
    id: randomUUID(), participant_id: offer.participant_id, analytics_id: offer.analytics_id, event,
  }))).execute();
}

async function present(db: Db, row: StoredOffer): Promise<Offer> {
  const { decision, withdrawn, expired } = await db.selectFrom('offers')
    .leftJoin('offer_decisions', 'offer_decisions.offer_id', 'offers.id')
    .leftJoin('offer_withdrawals', 'offer_withdrawals.offer_id', 'offers.id')
    .select(['offer_decisions.decision', 'offer_withdrawals.withdrawn_at as withdrawn'])
    .select(eb => eb('offers.expires_at', '<=', sql<Date>`statement_timestamp()`).as('expired'))
    .where('offers.id', '=', row.id).executeTakeFirstOrThrow();
  return toOffer(row, decision, withdrawn, expired);
}

function toOffer(row: StoredOffer, decision: 'accept' | 'decline' | null, withdrawn: unknown, expired: unknown): Offer {
  let status: Offer['status'] = 'pending';
  if (decision === 'accept') status = 'accepted';
  else if (decision === 'decline') status = 'declined';
  else if (withdrawn) status = 'withdrawn';
  else if (expired) status = 'expired';
  return {
    id: row.id, participantId: row.participant_id, analyticsId: row.analytics_id,
    status, rewardCents: row.reward_cents, currency: row.currency, expiresAt: row.expires_at,
    terms: {
      version: row.terms_version, recipient: row.recipient, purpose: row.purpose,
      retentionDays: row.retention_days, fields: [row.permitted_field],
    },
  };
}

function validateQuote(input: CreateOffer): { participantId: string; sourceEventId: string } {
  const participantId = uuid(input.participantId);
  const sourceEventId = uuid(input.sourceEventId);
  if (Object.keys(input).some(key => !['participantId', 'sourceEventId', 'rewardCents', 'expiresAt'].includes(key))) {
    throw new StoreError('invalid_input', 'An offer may contain only the event reference and quote inputs');
  }
  if (!Number.isInteger(input.rewardCents) || input.rewardCents < 1 || input.rewardCents > 2_147_483_647
      || !(input.expiresAt instanceof Date) || !Number.isFinite(input.expiresAt.getTime())) {
    throw new StoreError('invalid_input', 'Invalid reward or offer expiry');
  }
  return { participantId, sourceEventId };
}

export async function createOffer(db: Db, input: CreateOffer): Promise<Offer> {
  validateQuote(input);
  return db.transaction().execute(tx => issueOffer(tx, input));
}

/** Issue or recover the quote for one source event inside the caller's transaction. */
export async function issueOffer(tx: Tx, input: CreateOffer): Promise<Offer> {
  const { participantId, sourceEventId } = validateQuote(input);
  const analyticsEnabled = await lockParticipant(tx, participantId, true);
  const inserted = await tx.insertInto('offers').values({
    id: randomUUID(), participant_id: participantId, source_event_id: sourceEventId, analytics_id: randomUUID(),
    terms_version: pilotTerms.version, recipient: pilotTerms.recipient, purpose: pilotTerms.purpose,
    permitted_field: pilotTerms.fields[0], retention_days: pilotTerms.retentionDays, reward_cents: input.rewardCents,
    currency: 'USD', expires_at: input.expiresAt,
  }).onConflict(conflict => conflict.column('source_event_id').doNothing()).returningAll().executeTakeFirst();

  if (inserted) {
    if (inserted.expires_at <= await now(tx)) throw new StoreError('expired', 'Offer has already expired');
    if (analyticsEnabled) await enqueue(tx, inserted, ['offer_created']);
    return present(tx, inserted);
  }
  const existing = await tx.selectFrom('offers').selectAll().where('participant_id', '=', participantId)
    .where('source_event_id', '=', sourceEventId).executeTakeFirst();
  if (!existing) throw new StoreError('not_found', 'Source event unavailable');
  if (existing.reward_cents !== input.rewardCents || existing.expires_at.getTime() !== input.expiresAt.getTime()) {
    throw new StoreError('conflict', 'Source event already has a different quote');
  }
  return present(tx, existing);
}

export async function getOffer(db: Db, participantId: string, offerId: string): Promise<Offer> {
  const row = await db.selectFrom('offers').selectAll().where('id', '=', uuid(offerId))
    .where('participant_id', '=', uuid(participantId)).executeTakeFirst();
  if (!row) throw new StoreError('not_found', 'Offer unavailable');
  return present(db, row);
}

/** The participant's inbox: every pending offer (up to `pendingLimit`), then the most recent decided, expired or withdrawn ones. */
export async function listOffers(db: Db, participantId: string, historyLimit = 50, pendingLimit = 100, source?: 'square'): Promise<Offer[]> {
  const owned = db.selectFrom('offers')
    .leftJoin('offer_decisions', 'offer_decisions.offer_id', 'offers.id')
    .leftJoin('offer_withdrawals', 'offer_withdrawals.offer_id', 'offers.id')
    .selectAll('offers').select(['offer_decisions.decision', 'offer_withdrawals.withdrawn_at as withdrawn'])
    .select(eb => eb('offers.expires_at', '<=', sql<Date>`statement_timestamp()`).as('expired'))
    .where('offers.participant_id', '=', uuid(participantId))
    .$if(source === 'square', query => query.where(eb => eb.exists(
      eb.selectFrom('source_purchases').select('offer_id').whereRef('source_purchases.offer_id', '=', 'offers.id')
        .where('source', '=', 'square')
    )));
  const open = sql<boolean>`offer_decisions.decision IS NULL AND offer_withdrawals.offer_id IS NULL AND offers.expires_at > statement_timestamp()`;
  const [pending, history] = await Promise.all([
    owned.where(open).orderBy('offers.created_at', 'desc').orderBy('offers.id').limit(pendingLimit).execute(),
    owned.where(sql<boolean>`NOT (${open})`).orderBy('offers.created_at', 'desc').orderBy('offers.id').limit(historyLimit).execute(),
  ]);
  return [...pending, ...history].map(({ decision, withdrawn, expired, ...row }) => toOffer(row, decision, withdrawn, expired));
}

export async function decideOffer(db: Db, input: OfferDecision): Promise<Offer> {
  const participantId = uuid(input.participantId);
  const offerId = uuid(input.offerId);
  const keys = ['participantId', 'offerId', 'decision'];
  if (input.decision === 'accept') keys.push('category');
  if (!['accept', 'decline'].includes(input.decision) || Object.keys(input).some(key => !keys.includes(key))
      || (input.decision === 'accept' && !purchaseCategories.has(input.category))) {
    throw new StoreError('invalid_input', 'Decision or contributed fields are invalid');
  }

  return db.transaction().execute(async tx => {
    const analyticsEnabled = await lockParticipant(tx, participantId, false);
    const offer = await tx.selectFrom('offers').selectAll().where('id', '=', offerId)
      .where('participant_id', '=', participantId).executeTakeFirst();
    if (!offer) throw new StoreError('not_found', 'Offer unavailable');

    const prior = await tx.selectFrom('offer_decisions').select('decision')
      .where('offer_id', '=', offer.id).executeTakeFirst();
    if (prior) {
      if (prior.decision !== input.decision) throw new StoreError('conflict', 'Offer already decided');
      if (input.decision === 'accept') {
        // A retention purge is final. Replays can return the original credit but cannot recreate data.
        const { differs } = await tx.selectNoFrom(
          sql<boolean>`accepted_category_differs(${offer.id}, ${input.category})`.as('differs'),
        ).executeTakeFirstOrThrow();
        if (differs) {
          throw new StoreError('conflict', 'Offer already accepted with a different category');
        }
      }
      return present(tx, offer);
    }

    const withdrawal = await tx.selectFrom('offer_withdrawals').select('offer_id')
      .where('offer_id', '=', offer.id).executeTakeFirst();
    if (withdrawal) throw new StoreError('withdrawn', 'Offer withdrawn');
    const decidedAt = await now(tx);
    if (offer.expires_at <= decidedAt) throw new StoreError('expired', 'Offer expired');
    await tx.insertInto('offer_decisions').values({
      offer_id: offer.id, decision: input.decision, decided_at: decidedAt,
    }).execute();
    if (input.decision === 'accept') {
      const deleteAfter = new Date(decidedAt.getTime() + offer.retention_days * 86_400_000);
      await tx.insertInto('contributions').values({ offer_id: offer.id, category: input.category, delete_after: deleteAfter }).execute();
      await tx.insertInto('reward_transfers').values({
        offer_id: offer.id, credit_participant_id: participantId, amount_cents: offer.reward_cents, currency: offer.currency,
      }).execute();
      await tx.insertInto('foundry_outbox').values({
        id: randomUUID(), record_id: offer.id, participant_id: participantId, seq: 1,
        operation: 'upsert', field: offer.permitted_field,
      }).execute();
      if (analyticsEnabled) await enqueue(tx, offer, ['offer_accepted', 'reward_credited']);
    } else if (analyticsEnabled) {
      await enqueue(tx, offer, ['offer_declined']);
    }
    return present(tx, offer);
  });
}

/** Removing expired payloads preserves the financial record. Scheduled runs use `sweepRetention`. */
export async function purgeExpiredContributions(db: Db): Promise<bigint> {
  return (await sweepRetention(db)).deleted;
}
