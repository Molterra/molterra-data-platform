// Run from the candidate checkout with an installed base checkout and a disposable PostgreSQL 16 database.
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { sql } from 'kysely';
import * as candidate from '../../packages/db/index.ts';

const baseDir = process.argv[2];
if (!baseDir || !process.env.DATABASE_URL) throw new Error('Supply the base checkout path and disposable DATABASE_URL.');
const base = await import(pathToFileURL(resolve(baseDir, 'packages/db/index.ts')).href);
const admin = candidate.openDatabase(process.env.DATABASE_URL);
const schema = 'ci_upgrade_' + randomUUID().replaceAll('-', '');
const connection = new URL(process.env.DATABASE_URL);
connection.searchParams.set('options', '-c search_path=' + schema);
const previousDb = base.openDatabase(connection.toString());
const nextDb = candidate.openDatabase(connection.toString());
const participantId = randomUUID();

async function snapshot(store, db, offerId) {
  const offer = await store.getOffer(db, participantId, offerId);
  const credits = await store.creditSummary(db, participantId);
  const fields = await store.readContributions(db, 'participant_access_request', participantId);
  return {
    status: offer.status, terms: offer.terms, expiresAt: offer.expiresAt,
    balanceCents: credits.balanceCents, currency: credits.currency, credits: credits.credits,
    fields,
  };
}

try {
  await sql`CREATE SCHEMA ${sql.id(schema)}`.execute(admin);
  try {
    await base.migrate(previousDb);
    const offer = await base.createOffer(previousDb, {
      participantId, sourceEventId: randomUUID(), rewardCents: 25,
      expiresAt: new Date(Date.now() + 86_400_000),
    });
    const decision = { participantId, offerId: offer.id, decision: 'accept', category: 'groceries' };
    await base.decideOffer(previousDb, decision);
    const before = await snapshot(base, previousDb, offer.id);
    assert.equal(before.status, 'accepted');
    assert.equal(before.balanceCents, 25);
    assert.equal(before.credits.length, 1);
    assert.equal(before.fields.length, 1);
    assert.equal(before.fields[0].category, 'groceries');

    await candidate.migrate(nextDb);
    await candidate.migrate(nextDb);
    assert.deepEqual(await snapshot(candidate, nextDb, offer.id), before);

    await candidate.decideOffer(nextDb, decision);
    assert.deepEqual(await snapshot(candidate, nextDb, offer.id), before);
    console.log('Upgrade, migration retry and decision replay preserved the issued terms, field deadline and single credit.');
  } finally {
    await sql`DROP SCHEMA ${sql.id(schema)} CASCADE`.execute(admin);
  }
} finally {
  await Promise.all([previousDb.destroy(), nextDb.destroy(), admin.destroy()]);
}
