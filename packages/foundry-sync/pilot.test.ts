import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { after, before, test } from 'node:test';
import { sql } from 'kysely';
import { createOffer, decideOffer, eraseParticipant, migrate, openDatabase, sweepRetention } from '../db/index.ts';
import { applyPilotEvent, assertPilotEvent, createPilotOffer, createPilotTables, pilotStudyId, readPilotCounts, readPilotEvent } from './pilot.ts';
import type { PilotEvent } from './pilot.ts';

const databaseUrl = process.env.DATABASE_URL;
if (!databaseUrl) throw new Error('Set DATABASE_URL to a disposable PostgreSQL database for the synthetic pilot tests.');
const admin = openDatabase(databaseUrl);
const schema = 'foundry_pilot_test_' + randomUUID().replaceAll('-', '');
const connection = new URL(databaseUrl);
connection.searchParams.set('options', ((connection.searchParams.get('options') ?? '') + ' -c search_path=' + schema).trim());
const db = openDatabase(connection.toString());

before(async () => {
  await sql`CREATE SCHEMA ${sql.id(schema)}`.execute(admin);
  await migrate(db);
  await createPilotTables(db);
});

after(async () => {
  try {
    await db.destroy();
    await sql`DROP SCHEMA IF EXISTS ${sql.id(schema)} CASCADE`.execute(admin);
  } finally {
    await admin.destroy();
  }
});

function sampleUpsert(recordId = randomUUID()): Extract<PilotEvent, { operation: 'upsert' }> {
  return {
    studyId: pilotStudyId, recordId, operation: 'upsert', termsVersion: 'purchase-category-v1',
    purpose: 'First-party purchase category research', recipient: 'Molterra', purchase_category: 'groceries',
    retainUntil: new Date(Date.now() + 60_000).toISOString(),
  };
}

test('only accepted, registered groceries offers yield grant-scoped records without participant linkage', async () => {
  const participantId = randomUUID();
  const first = await createPilotOffer(db, participantId);
  const second = await createPilotOffer(db, participantId);
  const declined = await createPilotOffer(db, participantId);
  const dining = await createPilotOffer(db, participantId);
  assert.equal(await readPilotEvent(db, first.recordId), null);
  assert.equal(await readPilotEvent(db, randomUUID()), null);
  await decideOffer(db, { participantId, offerId: declined.offer.id, decision: 'decline' });
  await decideOffer(db, { participantId, offerId: dining.offer.id, decision: 'accept', category: 'dining' });
  assert.equal(await readPilotEvent(db, declined.recordId), null);
  assert.equal(await readPilotEvent(db, dining.recordId), null);

  const ordinary = await createOffer(db, { participantId, sourceEventId: randomUUID(), expiresAt: new Date(Date.now() + 60_000), rewardCents: 25 });
  await decideOffer(db, { participantId, offerId: ordinary.id, decision: 'accept', category: 'groceries' });
  assert.equal(await readPilotEvent(db, ordinary.id), null);

  const grantKeys = new Set<string>();
  for (const fixture of [first, second]) {
    await decideOffer(db, { participantId, offerId: fixture.offer.id, decision: 'accept', category: 'groceries' });
    const event = await readPilotEvent(db, fixture.recordId.toUpperCase());
    assert.ok(event?.operation === 'upsert');
    assert.deepEqual(event, { ...sampleUpsert(), recordId: fixture.recordId, retainUntil: event.retainUntil });
    assert.ok(Date.parse(event.retainUntil) > Date.now());
    assert.deepEqual(event, await readPilotEvent(db, fixture.recordId));
    assert.ok(![participantId, fixture.offer.id, fixture.offer.analyticsId].includes(event.recordId));
    grantKeys.add(event.recordId);
  }
  assert.equal(grantKeys.size, 2);
  const access = await db.selectFrom('contribution_access_log').select('purpose')
    .where('participant_id', '=', participantId).execute();
  assert.ok(access.length > 0 && access.every(row => row.purpose === 'pilot_research'));

  await eraseParticipant(db, participantId);
  assert.equal(await readPilotEvent(db, declined.recordId), null);
  for (const recordId of grantKeys) {
    const tombstone = { operation: 'delete', studyId: pilotStudyId, recordId };
    assert.deepEqual(await readPilotEvent(db, recordId), tombstone);
    assert.deepEqual(await readPilotEvent(db, recordId), tombstone);
    const { rows } = await sql`SELECT * FROM foundry_pilot_grants WHERE record_id = ${recordId}`.execute(db);
    assert.deepEqual(rows, [{ record_id: recordId, offer_id: null }]);
  }
});

test('an expired accepted field produces only a tombstone, before and after the source retention sweep', async () => {
  const participantId = randomUUID();
  const offerId = randomUUID();
  const recordId = randomUUID();
  await db.transaction().execute(async tx => {
    await tx.insertInto('participants').values({ id: participantId }).execute();
    await tx.insertInto('offers').values({
      id: offerId, participant_id: participantId, source_event_id: randomUUID(), analytics_id: randomUUID(),
      terms_version: 'purchase-category-v1', recipient: 'Molterra', purpose: 'First-party purchase category research',
      permitted_field: 'purchase_category', retention_days: 30, reward_cents: 25, currency: 'USD',
      created_at: new Date(0), expires_at: new Date(86_400_000),
    }).execute();
    await tx.insertInto('offer_decisions').values({ offer_id: offerId, decision: 'accept', decided_at: new Date(1000) }).execute();
    await tx.insertInto('contributions').values({
      offer_id: offerId, category: 'groceries', delete_after: new Date(1000 + 30 * 86_400_000),
    }).execute();
    await tx.insertInto('reward_transfers').values({
      offer_id: offerId, credit_participant_id: participantId, amount_cents: 25, currency: 'USD', recorded_at: new Date(1000),
    }).execute();
    await sql`INSERT INTO foundry_pilot_grants (record_id, offer_id) VALUES (${recordId}, ${offerId})`.execute(tx);
  });
  const tombstone = { studyId: pilotStudyId, recordId, operation: 'delete' };
  assert.deepEqual(await readPilotEvent(db, recordId), tombstone);
  assert.equal((await sweepRetention(db)).deleted, 1n);
  assert.deepEqual(await readPilotEvent(db, recordId), tombstone);
});

test('delete before or concurrent with delivery is terminal across a fresh database connection', async () => {
  const upsert = sampleUpsert();
  const tombstone: PilotEvent = { operation: 'delete', studyId: pilotStudyId, recordId: upsert.recordId };
  await applyPilotEvent(db, tombstone);
  const racing = sampleUpsert();
  await Promise.all([
    applyPilotEvent(db, racing),
    applyPilotEvent(db, { ...tombstone, recordId: racing.recordId }),
    applyPilotEvent(db, racing),
  ]);
  const reopened = openDatabase(connection.toString());
  try {
    await applyPilotEvent(reopened, upsert);
    await applyPilotEvent(reopened, racing);
    await applyPilotEvent(reopened, tombstone);
    assert.deepEqual(await readPilotCounts(reopened), []);
    for (const { recordId } of [upsert, racing]) {
      const { rows } = await sql`SELECT * FROM foundry_pilot_projection WHERE record_id = ${recordId}`.execute(reopened);
      assert.deepEqual(rows, [{ record_id: recordId, purchase_category: null, retain_until: null }]);
    }
  } finally {
    await reopened.destroy();
  }
});

test('expired deliveries and expired stored fields permanently lose the value and deadline', async () => {
  const active = sampleUpsert();
  await applyPilotEvent(db, active);
  await applyPilotEvent(db, active);
  assert.deepEqual(await readPilotCounts(db), [{ purchase_category: 'groceries', count: 1 }]);
  // Advance the fixture's stored deadline without timers.
  await sql`UPDATE foundry_pilot_projection SET retain_until = statement_timestamp() WHERE record_id = ${active.recordId}`.execute(db);
  assert.deepEqual(await readPilotCounts(db), []);
  const expired = { ...sampleUpsert(), retainUntil: new Date(0).toISOString() };
  await applyPilotEvent(db, expired);
  for (const { recordId } of [active, expired]) {
    await applyPilotEvent(db, { ...active, recordId });
    const { rows } = await sql`SELECT purchase_category, retain_until FROM foundry_pilot_projection WHERE record_id = ${recordId}`.execute(db);
    assert.deepEqual(rows, [{ purchase_category: null, retain_until: null }]);
  }
});

test('supplied fields, terms, category and study must exactly match the wire contract', async () => {
  const event = sampleUpsert();
  const terminal = { operation: 'delete', recordId: event.recordId, studyId: pilotStudyId };
  const invalid = [
    { ...event, participantId: randomUUID() }, { ...event, purchase_category: 'dining' },
    { ...event, termsVersion: 'other' }, { ...event, purpose: 'other' }, { ...event, recipient: 'other' },
    { ...event, studyId: 'other' }, { ...event, operation: 'update' }, { ...event, recordId: 'invalid' },
    { ...event, retainUntil: 'NaN' }, { ...event, retainUntil: '2027-01-01' },
    { ...terminal, purchase_category: 'groceries' }, { ...terminal, retainUntil: event.retainUntil },
  ];
  for (const supplied of invalid) {
    assert.throws(() => assertPilotEvent(supplied));
    await assert.rejects(applyPilotEvent(db, supplied as PilotEvent));
  }
  assert.deepEqual(await readPilotCounts(db), []);
});
