import { sql, type Kysely } from 'kysely';
import { lockParticipant, StoreError, type Database } from '../../packages/db/index.ts';

const states = new Set('AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY'.split(' '));
const areas = new Set(['purchases', 'rides', 'assistants', 'places', 'bills', 'merchants']);
export const accountTerms = {
  version: 'account-v1',
  notice: 'Molterra will save your legal name, birth date, home state, ZIP, selected areas and reward, precise location and analytics choices with the time you save them. We use them to check eligibility and restore setup until you delete your account. No payment or research sharing is involved. You can skip saving.',
} as const;
const fields = ['terms', 'acceptAccountStorage', 'firstName', 'lastName', 'birthDate', 'state', 'zip', 'areas', 'rewardProgram', 'preciseLocation', 'analytics'];
type Account = {
  terms: 'account-v1'; firstName: string; lastName: string; birthDate: string; state: string; zip: string;
  areas: string[]; rewardProgram: boolean; preciseLocation: boolean; analytics: boolean;
  savedAt?: string;
};

function adult(date: string, now: Date) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return false;
  const birth = new Date(date + 'T00:00:00Z');
  if (!Number.isFinite(birth.getTime()) || birth.toISOString().slice(0, 10) !== date) return false;
  const today = now.toISOString().slice(0, 10);
  const age = now.getUTCFullYear() - birth.getUTCFullYear() - Number(today.slice(5) < date.slice(5));
  return age >= 18 && age <= 120;
}

export function parseAccount(raw: string | null): Account | null {
  if (!raw) return null;
  let input: unknown;
  try { input = JSON.parse(raw); } catch { return null; }
  if (!input || typeof input !== 'object' || Array.isArray(input)) return null;
  const value = input as Record<string, unknown>;
  const count = fields.length + Number(typeof value.savedAt === 'string');
  if (Object.keys(value).length !== count || !fields.every(key => Object.hasOwn(value, key))) return null;
  if (value.terms !== accountTerms.version || value.acceptAccountStorage !== true || ![value.firstName, value.lastName].every(name =>
    typeof name === 'string' && name === name.trim() && /^[\p{L}\p{M}\p{Pd} .·’'ʻʼ]{1,60}$/u.test(name) && /\p{L}/u.test(name))
    || typeof value.birthDate !== 'string' || !adult(value.birthDate, new Date())
    || typeof value.state !== 'string' || !states.has(value.state)
    || typeof value.zip !== 'string' || !/^\d{5}$/.test(value.zip)
    || !Array.isArray(value.areas) || !value.areas.every(area => areas.has(area))
    || new Set(value.areas).size !== value.areas.length
    || typeof value.rewardProgram !== 'boolean' || typeof value.preciseLocation !== 'boolean'
    || typeof value.analytics !== 'boolean') return null;
  return value as Account;
}

export async function readAccount(db: Kysely<Database>, id: string) {
  const result = await sql<Account & { savedAt: string }>`
    SELECT terms, first_name AS "firstName", last_name AS "lastName", to_char(birth_date, 'YYYY-MM-DD') AS "birthDate",
      state, zip, areas, reward_program AS "rewardProgram", precise_location AS "preciseLocation",
      analytics_enabled AS analytics, to_char(saved_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') AS "savedAt"
    FROM account_setup JOIN participants ON id = participant_id WHERE participant_id = ${id}`.execute(db);
  return result.rows[0] ?? null;
}

/** Refuse writes if the erasure connection cannot remove this database's identities. */
export async function canErase(db: Kysely<Database>, deletion: Kysely<Database>): Promise<boolean> {
  const inspect = sql<{ target: string; allowed: boolean }>`
    SELECT json_build_array(current_database(), pg_postmaster_start_time() AT TIME ZONE 'UTC',
      'account_setup'::regclass::oid, 'erase_participant(uuid)'::regprocedure::oid)::text AS target,
      has_function_privilege('erase_participant(uuid)', 'EXECUTE') AND
      has_table_privilege('pending_analytics_erasure', 'INSERT') AS allowed`;
  try {
    const [service, eraser] = await Promise.all([inspect.execute(db), inspect.execute(deletion)]);
    return eraser.rows[0].allowed && eraser.rows[0].target === service.rows[0].target;
  } catch {
    return false;
  }
}

export async function saveAccount(db: Kysely<Database>, id: string, input: Account) {
  return db.transaction().execute(async tx => {
    await lockParticipant(tx, id, false);
    const prior = await readAccount(tx, id);
    if (prior?.savedAt !== input.savedAt) throw new StoreError('conflict', 'Setup changed on another device');
    if (prior && (['firstName', 'lastName', 'birthDate', 'state', 'zip'] as const).some(key => prior[key] !== input[key])) {
      throw new StoreError('conflict', 'Profile already saved');
    }
    await sql`INSERT INTO account_setup (participant_id, terms, first_name, last_name, birth_date, state, zip,
      areas, reward_program, precise_location)
      VALUES (${id}, ${input.terms}, ${input.firstName}, ${input.lastName}, ${input.birthDate}, ${input.state},
        ${input.zip}, ${input.areas}, ${input.rewardProgram}, ${input.preciseLocation})
      ON CONFLICT (participant_id) DO UPDATE SET areas = excluded.areas, reward_program = excluded.reward_program,
        precise_location = excluded.precise_location,
        saved_at = greatest(clock_timestamp(), account_setup.saved_at + interval '1 microsecond')`.execute(tx);
    await tx.updateTable('participants').set({ analytics_enabled: input.analytics }).where('id', '=', id).execute();
    if (!input.analytics) {
      await tx.deleteFrom('analytics_outbox').where('participant_id', '=', id).where('sent_at', 'is', null).execute();
    }
    return readAccount(tx, id);
  });
}
