import type { PurchaseCategory } from '../db/schema.ts';

export const FOUNDRY_SCHEMA_VERSION = 'consumer-contribution-v1' as const;

const uuidFormat = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const allowedCategories = new Set<PurchaseCategory>(['groceries', 'transport', 'dining', 'other']);
const allowedFields = new Set(['purchase_category'] as const);

export type AllowedFoundryField = 'purchase_category';

interface FoundryEventBase {
  schemaVersion: typeof FOUNDRY_SCHEMA_VERSION;
  eventId: string;
  recordId: string;
  seq: number;
  field: AllowedFoundryField;
}

export interface FoundryUpsertEvent extends FoundryEventBase {
  operation: 'upsert';
  termsVersion: string;
  recipient: string;
  purpose: string;
  retainUntil: string;
  value: PurchaseCategory;
}

export interface FoundryDeleteEvent extends FoundryEventBase {
  operation: 'delete';
}

export type FoundrySyncEvent = FoundryUpsertEvent | FoundryDeleteEvent;

const baseKeys = ['schemaVersion', 'eventId', 'recordId', 'seq', 'field', 'operation'] as const;
const upsertKeys = [...baseKeys, 'termsVersion', 'recipient', 'purpose', 'retainUntil', 'value'] as const;

function isUuid(value: unknown): value is string {
  return typeof value === 'string' && uuidFormat.test(value);
}

function isNonEmptyString(value: unknown): value is string {
  return typeof value === 'string' && value.trim().length > 0;
}

function isIsoUtc(value: unknown): value is string {
  if (typeof value !== 'string') return false;
  const parsed = Date.parse(value);
  return Number.isFinite(parsed) && new Date(parsed).toISOString() === value;
}

/** Fail-closed allowlist check so only consented fields and opaque keys leave Postgres. */
export function assertFoundrySyncEvent(value: unknown): asserts value is FoundrySyncEvent {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw new Error('Expected a Foundry sync event object.');
  }
  const event = value as Record<string, unknown>;
  if (event.schemaVersion !== FOUNDRY_SCHEMA_VERSION) {
    throw new Error('Unsupported Foundry sync schema version.');
  }
  if (!isUuid(event.eventId) || !isUuid(event.recordId)) {
    throw new Error('Invalid Foundry event or record identifier.');
  }
  if (typeof event.seq !== 'number' || !Number.isSafeInteger(event.seq) || event.seq < 1) {
    throw new Error('Invalid Foundry sequence ordinal.');
  }
  if (typeof event.field !== 'string' || !allowedFields.has(event.field as AllowedFoundryField)) {
    throw new Error('Field is not allowlisted for Foundry sync.');
  }

  let expectedKeys: readonly string[];
  if (event.operation === 'upsert') {
    expectedKeys = upsertKeys;
    if (!isNonEmptyString(event.termsVersion) || !isNonEmptyString(event.recipient) || !isNonEmptyString(event.purpose)) {
      throw new Error('Missing consent grant metadata on Foundry upsert.');
    }
    if (!isIsoUtc(event.retainUntil)) {
      throw new Error('Invalid retainUntil timestamp on Foundry upsert.');
    }
    if (typeof event.value !== 'string' || !allowedCategories.has(event.value as PurchaseCategory)) {
      throw new Error('Invalid purchase_category value on Foundry upsert.');
    }
  } else if (event.operation === 'delete') {
    expectedKeys = baseKeys;
  } else {
    throw new Error('Unknown Foundry sync operation.');
  }

  const actualKeys = Object.keys(event);
  if (actualKeys.length !== expectedKeys.length || !expectedKeys.every(key => Object.hasOwn(event, key))) {
    throw new Error('Unexpected fields on Foundry sync event.');
  }
}
