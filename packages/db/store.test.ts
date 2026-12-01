import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { after, before, test } from 'node:test';
import { sql } from 'kysely';
import type { Kysely } from 'kysely';
import { createOffer, decideOffer, getOffer, migrate, openDatabase, purgeExpiredContributions, setAnalyticsConsent, StoreError } from './index.ts';
import type { CreateOffer, Database } from './index.ts';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database before running database tests.');
const admin = openDatabase(connectionString);
const schemaName = 'consumer_test_' + randomUUID().replaceAll('-', '');
let db: Kysely<Database>;

before(async () => {
  await sql`CREATE SCHEMA ${sql.id(schemaName)}`.execute(admin);
  const connection = new URL(connectionString);
  const previousOptions = connection.searchParams.get('options') ?? '';
  connection.searchParams.set('options', (previousOptions + ' -c search_path=' + schemaName).trim());
  db = openDatabase(connection.toString());
  await migrate(db);
  await migrate(db);
});

after(async () => {
  try {
    if (db) await db.destroy();
    await sql`DROP SCHEMA IF EXISTS ${sql.id(schemaName)} CASCADE`.execute(admin);
  } finally {
    await admin.destroy();
  }
});

function quote(): CreateOffer {
  return { participantId: randomUUID(), sourceEventId: randomUUID(), rewardCents: 25, expiresAt: new Date(Date.now() + 3_600_000) };
}

async function seedHistoricalQuote(input: CreateOffer): Promise<string> {
  const id = randomUUID();
  await db.insertInto('participants').values({ id: input.participantId }).execute();
  await db.insertInto('offers').values({
    id, participant_id: input.participantId, source_event_id: input.sourceEventId, analytics_id: randomUUID(),
    terms_version: 'purchase-category-v1', recipient: 'Molterra', purpose: 'First-party purchase category research',
    permitted_field: 'purchase_category', retention_days: 30, reward_cents: 25, currency: 'USD',
    created_at: new Date(0), expires_at: new Date(86_400_000),
  }).execute();
  return id;
}

function storeCode(code: StoreError['code']) {
  return (error: unknown) => error instanceof StoreError && error.code === code;
}

test('concurrent offer and accept retries produce one consent, one contribution, one balanced credit', async () => {
  const input = quote();
  await setAnalyticsConsent(db, input.participantId, true);
  const [first, replay] = await Promise.all([createOffer(db, input), createOffer(db, input)]);
  assert.equal(first.id, replay.id);
  assert.deepEqual(first.terms, {
    version: 'purchase-category-v1', recipient: 'Molterra', purpose: 'First-party purchase category research',
    retentionDays: 30, fields: ['purchase_category'],
  });
  assert.deepEqual(await db.selectFrom('contributions').selectAll().where('offer_id', '=', first.id).execute(), []);
  await assert.rejects(createOffer(db, { ...input, rewardCents: 100 }), storeCode('conflict'));
  await assert.rejects(createOffer(db, { ...input, participantId: randomUUID() }), storeCode('not_found'));
  const accepted = { participantId: input.participantId, offerId: first.id, decision: 'accept', category: 'groceries' } as const;
  const results = await Promise.all(Array.from({ length: 4 }, () => decideOffer(db, accepted)));
  assert.ok(results.every(result => result.status === 'accepted'));
  await assert.rejects(decideOffer(db, { ...accepted, category: 'other' }), storeCode('conflict'));
  await assert.rejects(decideOffer(db, { participantId: input.participantId, offerId: first.id, decision: 'decline' }), storeCode('conflict'));

  const [transfer] = await db.selectFrom('reward_transfers').selectAll().where('offer_id', '=', first.id).execute();
  assert.ok(transfer);
  assert.deepEqual([transfer.debit_account, transfer.credit_participant_id, transfer.amount_cents, transfer.currency],
    ['molterra_reward_pool', input.participantId, 25, 'USD']);
  const decision = await db.selectFrom('offer_decisions').selectAll().where('offer_id', '=', first.id).executeTakeFirstOrThrow();
  const contribution = await db.selectFrom('contributions').selectAll().where('offer_id', '=', first.id).executeTakeFirstOrThrow();
  assert.equal(contribution.category, 'groceries');
  assert.equal(contribution.delete_after.getTime() - decision.decided_at.getTime(), 30 * 86_400_000);
  const analytics = await db.selectFrom('analytics_outbox').selectAll().where('participant_id', '=', input.participantId).execute();
  assert.deepEqual(analytics.map(row => row.event).sort(), ['offer_accepted', 'offer_created', 'reward_credited']);
  assert.ok(analytics.every(row => row.analytics_id === first.analyticsId && row.analytics_id !== input.participantId));
  assert.ok(analytics.every(row => !JSON.stringify(row).includes('groceries')));
  await assert.rejects(db.updateTable('offers').set({ reward_cents: 99 }).where('id', '=', first.id).execute(), /immutable/);
  await assert.rejects(db.deleteFrom('reward_transfers').where('offer_id', '=', first.id).execute(), /immutable/);
  await assert.rejects(sql`TRUNCATE reward_transfers`.execute(db), /immutable/);
});

test('owner-scoped decline accepts no payload, issues no credit and produces no metrics by default', async () => {
  const input = quote();
  const offer = await createOffer(db, input);
  const other = randomUUID();
  await setAnalyticsConsent(db, other, true);
  await assert.rejects(getOffer(db, other, offer.id), storeCode('not_found'));
  await assert.rejects(decideOffer(db, { participantId: other, offerId: offer.id, decision: 'decline' }), storeCode('not_found'));
  const decline = { participantId: input.participantId, offerId: offer.id, decision: 'decline' } as const;
  const includesData = { ...decline, category: 'groceries' };
  await assert.rejects(decideOffer(db, includesData), storeCode('invalid_input'));
  assert.equal((await decideOffer(db, decline)).status, 'declined');
  assert.equal((await decideOffer(db, decline)).status, 'declined');
  await assert.rejects(decideOffer(db, { ...decline, decision: 'accept', category: 'dining' }), storeCode('conflict'));
  assert.deepEqual(await db.selectFrom('contributions').selectAll().where('offer_id', '=', offer.id).execute(), []);
  assert.deepEqual(await db.selectFrom('reward_transfers').selectAll().where('offer_id', '=', offer.id).execute(), []);
  assert.deepEqual(await db.selectFrom('analytics_outbox').selectAll().where('participant_id', '=', input.participantId).execute(), []);
});

test('one concurrent opposing decision wins and its material effects agree', async () => {
  const input = quote();
  const offer = await createOffer(db, input);
  const options = { participantId: input.participantId, offerId: offer.id };
  const results = await Promise.allSettled([
    decideOffer(db, { ...options, decision: 'decline' }),
    decideOffer(db, { ...options, decision: 'accept', category: 'transport' }),
  ]);
  const completed = results.filter(result => result.status === 'fulfilled');
  const failed = results.filter(result => result.status === 'rejected');
  assert.equal(completed.length, 1);
  assert.equal(failed.length, 1);
  assert.ok(storeCode('conflict')(failed[0]?.reason));
  const stored = await getOffer(db, input.participantId, offer.id);
  const rewards = await db.selectFrom('reward_transfers').selectAll().where('offer_id', '=', offer.id).execute();
  assert.equal(rewards.length, stored.status === 'accepted' ? 1 : 0);
});

test('analytics revocation clears outstanding events and a later opt-in never backfills them', async () => {
  const input = quote();
  await setAnalyticsConsent(db, input.participantId, true);
  const offer = await createOffer(db, input);
  await setAnalyticsConsent(db, input.participantId, false);
  await decideOffer(db, { participantId: input.participantId, offerId: offer.id, decision: 'decline' });
  await setAnalyticsConsent(db, input.participantId, true);
  assert.deepEqual(await db.selectFrom('analytics_outbox').selectAll().where('participant_id', '=', input.participantId).execute(), []);
});

test('a failed credit rolls back consent, category and analytics writes together', async () => {
  const input = quote();
  await setAnalyticsConsent(db, input.participantId, true);
  const offer = await createOffer(db, input);
  await sql`CREATE FUNCTION reject_test_credit() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN RAISE EXCEPTION 'simulated credit failure'; END; $$`.execute(db);
  await sql`CREATE TRIGGER simulate_credit_failure BEFORE INSERT ON reward_transfers
    FOR EACH ROW EXECUTE FUNCTION reject_test_credit()`.execute(db);
  try {
    await assert.rejects(decideOffer(db, { participantId: input.participantId, offerId: offer.id, decision: 'accept', category: 'other' }), /simulated credit failure/);
  } finally {
    await sql`DROP TRIGGER simulate_credit_failure ON reward_transfers`.execute(db);
  }
  assert.equal((await getOffer(db, input.participantId, offer.id)).status, 'pending');
  assert.deepEqual(await db.selectFrom('contributions').selectAll().where('offer_id', '=', offer.id).execute(), []);
  const events = await db.selectFrom('analytics_outbox').select('event').where('participant_id', '=', input.participantId).execute();
  assert.deepEqual(events, [{ event: 'offer_created' }]);
});

test('an expired offer cannot create a contribution or credit', async () => {
  const input = quote();
  await assert.rejects(createOffer(db, { ...input, expiresAt: new Date(0) }), storeCode('expired'));
  assert.deepEqual(await db.selectFrom('offers').selectAll().where('source_event_id', '=', input.sourceEventId).execute(), []);

  const id = await seedHistoricalQuote(input);
  assert.equal((await getOffer(db, input.participantId, id)).status, 'expired');
  await assert.rejects(decideOffer(db, { participantId: input.participantId, offerId: id, decision: 'accept', category: 'other' }), storeCode('expired'));
  assert.deepEqual(await db.selectFrom('reward_transfers').selectAll().where('offer_id', '=', id).execute(), []);
});

test('retention purge preserves credit and replays cannot restore the original category', async () => {
  const input = quote();
  const offerId = await seedHistoricalQuote(input);
  const decision = { participantId: input.participantId, offerId: offerId, decision: 'accept', category: 'dining' } as const;
  // Seed an already-retained historical contribution beside a current one.
  const currentInput = quote();
  const current = await createOffer(db, currentInput);
  await decideOffer(db, { participantId: currentInput.participantId, offerId: current.id, decision: 'accept', category: 'other' });
  const historicalInstant = new Date(1000);
  await db.transaction().execute(async tx => {
    await tx.insertInto('offer_decisions').values({ offer_id: offerId, decision: 'accept', decided_at: historicalInstant }).execute();
    await tx.insertInto('contributions').values({
      offer_id: offerId, category: 'dining', delete_after: new Date(historicalInstant.getTime() + 30 * 86_400_000),
    }).execute();
    await tx.insertInto('reward_transfers').values({
      offer_id: offerId, credit_participant_id: input.participantId, amount_cents: input.rewardCents,
      currency: 'USD', recorded_at: historicalInstant,
    }).execute();
  });
  await assert.rejects(db.updateTable('contributions').set({ category: 'other' }).where('offer_id', '=', offerId).execute(), /immutable/);
  assert.equal(await purgeExpiredContributions(db), 1n);
  assert.ok(await db.selectFrom('contributions').select('offer_id').where('offer_id', '=', current.id).executeTakeFirst());
  assert.equal((await decideOffer(db, decision)).status, 'accepted');
  assert.deepEqual(await db.selectFrom('contributions').selectAll().where('offer_id', '=', offerId).execute(), []);
  assert.equal((await db.selectFrom('reward_transfers').selectAll().where('offer_id', '=', offerId).execute()).length, 1);
});

test('offer intake rejects payload fields and consented declines emit one terminal event', async () => {
  const input = quote();
  const withRawData = { ...input, receiptText: 'private receipt sentinel' };
  await assert.rejects(createOffer(db, withRawData), storeCode('invalid_input'));
  await assert.rejects(createOffer(db, { ...input, rewardCents: 0 }), storeCode('invalid_input'));
  await setAnalyticsConsent(db, input.participantId, true);
  const offer = await createOffer(db, input);
  const decline = { participantId: input.participantId, offerId: offer.id, decision: 'decline' } as const;
  await Promise.all([decideOffer(db, decline), decideOffer(db, decline)]);
  const events = await db.selectFrom('analytics_outbox').select('event').where('participant_id', '=', input.participantId).execute();
  assert.deepEqual(events.map(row => row.event).sort(), ['offer_created', 'offer_declined']);
});
