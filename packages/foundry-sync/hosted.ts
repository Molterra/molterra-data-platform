import { setTimeout as delay } from 'node:timers/promises';
import type { PurchaseCategory } from '../db/schema.ts';
import { assertPilotEvent, type PilotEvent } from './pilot.ts';
import { molterraFoundryOrigin, requirePilotOrigin } from './hosted-origin.ts';

function required(env: NodeJS.ProcessEnv, key: string): string {
  const value = env[key]?.trim();
  if (!value) throw new Error(`Missing ${key} for the synthetic Foundry pilot.`);
  return value;
}

function segment(value: string): string {
  if (value === '.' || value === '..') throw new Error('Invalid Foundry resource name.');
  return encodeURIComponent(value);
}

function validAttempt(attempt: number): void {
  if (!Number.isSafeInteger(attempt) || attempt < 1) throw new Error('Invalid delivery attempt.');
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function createHostedPilot(
  env: NodeJS.ProcessEnv = process.env,
  request: typeof fetch = fetch,
  polling = { timeoutMs: Number(env.FOUNDRY_PILOT_READ_TIMEOUT_MS ?? 120_000), intervalMs: 1_000 },
) {
  const origin = requirePilotOrigin(env.FOUNDRY_PILOT_ORIGIN ?? molterraFoundryOrigin);
  if (!Number.isSafeInteger(polling.timeoutMs) || polling.timeoutMs < 1 || polling.timeoutMs > 3_600_000) {
    throw new Error('Foundry read timeout must be between 1 and 3600000 milliseconds.');
  }
  const token = required(env, 'FOUNDRY_PILOT_TOKEN');
  const dataset = segment(required(env, 'FOUNDRY_PILOT_STREAM_DATASET_RID'));
  const branch = segment(env.FOUNDRY_PILOT_STREAM_BRANCH ?? 'master');
  const ontology = segment(required(env, 'FOUNDRY_PILOT_ONTOLOGY'));
  const type = segment(required(env, 'FOUNDRY_PILOT_STATE_TYPE'));
  const stream = `/api/v2/highScale/streams/datasets/${dataset}/streams/${branch}/publishRecord`;
  const objects = `/api/v2/ontologies/${ontology}/objects/${type}/search`;

  async function post(path: string, payload: unknown, signal: AbortSignal) {
    const response = await request(origin + path, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      redirect: 'error',
      signal,
      body: JSON.stringify(payload),
    });
    if (!response.ok) {
      throw new Error(`Foundry ${path === stream ? 'publish' : 'readback'} failed (HTTP ${response.status}).`);
    }
    return response;
  }

  async function read(event: PilotEvent, activeOnly: boolean, signal: AbortSignal) {
    const recordFilter = { type: 'eq', field: 'recordId', value: event.recordId };
    const payload = {
      where: activeOnly
        ? { type: 'and', value: [recordFilter, { type: 'eq', field: 'purchaseCategory', value: 'groceries' }] }
        : recordFilter,
      select: ['recordId', 'studyId', 'lastAttempt', 'lastDeleteAttempt', 'deleted', 'tombstoned', 'purchaseCategory'],
      pageSize: 2,
    };
    const response = await post(objects, payload, signal);
    const page: unknown = await response.json().catch(() => {
      throw new Error('Foundry returned invalid JSON for pilot readback.');
    });
    if (!isObject(page) || !Array.isArray(page.data) || page.data.length > 1 || page.nextPageToken != null) {
      throw new Error('Foundry returned an ambiguous pilot object search result.');
    }
    const row: unknown = page.data[0];
    if (row === undefined) return null;
    if (!isObject(row) || row.__primaryKey !== event.recordId || row.recordId !== event.recordId ||
        row.studyId !== event.studyId || typeof row.lastAttempt !== 'number' ||
        !Number.isSafeInteger(row.lastAttempt) || row.lastAttempt < 0 ||
        typeof row.lastDeleteAttempt !== 'number' || !Number.isSafeInteger(row.lastDeleteAttempt) || row.lastDeleteAttempt < 0 ||
        typeof row.deleted !== 'boolean' ||
        typeof row.tombstoned !== 'boolean') {
      throw new Error('Foundry returned an invalid pilot projection.');
    }
    return { lastAttempt: row.lastAttempt, lastDeleteAttempt: row.lastDeleteAttempt, deleted: row.deleted, tombstoned: row.tombstoned, category: row.purchaseCategory };
  }

  return {
    async deliver(event: PilotEvent, attempt: number) {
      assertPilotEvent(event);
      validAttempt(attempt);
      await post(stream, { record: { ...event, attempt } }, AbortSignal.timeout(15_000));
    },

    async checkpoint(event: PilotEvent, attempt: number, expected: PurchaseCategory | null): Promise<0 | 1> {
      assertPilotEvent(event);
      validAttempt(attempt);
      const deadline = Date.now() + polling.timeoutMs;
      const signal = AbortSignal.timeout(polling.timeoutMs);
      do {
        const receipt = await read(event, false, signal);
        // Deletion is terminal even if an earlier publish never arrived. An upsert (including
        // the deliberate stale replay) still needs its own contiguous delivery acknowledgement.
        const observed = event.operation === 'delete' ? receipt?.lastDeleteAttempt : receipt?.lastAttempt;
        if (observed !== undefined && observed > attempt) throw new Error('Foundry advanced past this delivery.');
        if (receipt && observed === attempt) {
          if (receipt.deleted !== (expected === null) || receipt.tombstoned !== (expected === null) ||
              (receipt.category ?? null) !== expected) {
            throw new Error('Foundry acknowledged the delivery with the wrong category or deletion state.');
          }
          const active = await read(event, true, signal);
          if (active === null && expected === null) return 0;
          if (active?.lastAttempt === attempt && !active.deleted && active.category === expected && expected !== null) {
            return 1;
          }
        }
        const remaining = deadline - Date.now();
        if (remaining > 0) await delay(Math.min(polling.intervalMs, remaining));
      } while (Date.now() < deadline);
      throw new Error('Foundry did not acknowledge the delivery and expose its expected active result before timeout.');
    },
  };
}
