import { sql, type Kysely } from 'kysely';
import { pilotRewardCents, pilotTerms } from '../contracts/demo.ts';
import { lockParticipant, StoreError, type Database } from './index.ts';

export type Delivery = 'accepted' | 'invalid' | 'retry';
export type CheckoutAlert = { device: string; offer: string; expires: Date; cents: number };

export async function setCheckoutDevice(db: Kysely<Database>, participant: string, device: string | null, fingerprint?: string) {
  await db.transaction().execute(async tx => {
    await lockParticipant(tx, participant, false);
    const link = await tx.selectFrom('source_links').select('id').where('source', '=', 'square')
      .where('participant_id', '=', participant).where('unlinked_at', 'is', null).executeTakeFirst();
    if (!device) {
      if (link) {
        const scope = fingerprint ? sql` AND encode(sha256(convert_to(device, 'UTF8')), 'hex') = ${fingerprint}` : sql``;
        await sql`DELETE FROM checkout_alerts WHERE link_id = ${link.id} ${scope}`.execute(tx);
      }
      return;
    }
    if (!link) throw new StoreError('not_found', 'Pair a store first');
    const { rows } = await sql`
      INSERT INTO checkout_alerts(link_id, device) VALUES (${link.id}, ${device})
      ON CONFLICT (link_id) DO UPDATE SET device = excluded.device, expires_at = excluded.expires_at
      RETURNING link_id`.execute(tx);
    if (!rows.length) throw new StoreError('conflict', 'Unable to register');
  });
}

// Only a verified checkout can set pending, in the same transaction as the quote.
// Recheck live terms and the link immediately before sending. Hold the cursor
// lock during the bounded request. An ambiguous outcome retries the same ID.
export async function dispatchCheckout(db: Kysely<Database>, deliver: (alert: CheckoutAlert) => Promise<Delivery>) {
  return db.transaction().execute(async tx => {
    await sql`DELETE FROM checkout_alerts WHERE expires_at <= now()`.execute(tx);
    const { rows: [row] } = await sql<CheckoutAlert & { link: string; attempts: number }>`
      SELECT a.device, a.link_id AS link, a.attempts, o.id AS offer, o.expires_at AS expires, o.reward_cents AS cents
      FROM checkout_alerts a
      JOIN source_links l ON l.id = a.link_id AND l.unlinked_at IS NULL
      JOIN offers o ON o.id = a.pending AND o.participant_id = l.participant_id
      JOIN source_purchases p ON p.offer_id = o.id AND p.refunded_at IS NULL
      WHERE a.pending IS NOT NULL AND a.next_at <= now() AND a.quiet_until <= now()
        AND a.expires_at > now() AND o.expires_at > now() AND a.attempts < 5
        AND o.terms_version = ${pilotTerms.version} AND o.recipient = ${pilotTerms.recipient}
        AND o.purpose = ${pilotTerms.purpose} AND o.permitted_field = ${pilotTerms.fields[0]}
        AND o.retention_days = ${pilotTerms.retentionDays} AND o.currency = 'USD'
        AND o.reward_cents = ${pilotRewardCents}
        AND NOT EXISTS (SELECT 1 FROM offer_decisions d WHERE d.offer_id = o.id)
        AND NOT EXISTS (SELECT 1 FROM offer_withdrawals w WHERE w.offer_id = o.id)
      ORDER BY a.next_at LIMIT 1 FOR UPDATE OF a SKIP LOCKED`.execute(tx);
    if (!row) return 'idle';
    let result: Delivery;
    try {
      result = await deliver({ device: row.device, offer: row.offer, cents: row.cents, expires: row.expires });
    } catch { result = 'retry'; }
    if (result === 'invalid') {
      await sql`DELETE FROM checkout_alerts WHERE link_id = ${row.link}`.execute(tx);
    } else if (result === 'accepted') {
      await sql`UPDATE checkout_alerts SET pending = NULL, quiet_until = now() + interval '30 minutes'
        WHERE link_id = ${row.link}`.execute(tx);
    } else {
      await sql`UPDATE checkout_alerts SET attempts = attempts + 1,
        next_at = now() + make_interval(secs => ${30 * 2 ** row.attempts}) WHERE link_id = ${row.link}`.execute(tx);
    }
    return result;
  });
}

export function message(alert: CheckoutAlert) {
  return {
    aps: {
      alert: { title: 'New checkout offer', body: 'Share one purchase category for $' + (alert.cents / 100).toFixed(2) + ' in simulated credit.' },
      sound: 'default',
    },
    checkoutOffer: alert.offer,
  };
}
