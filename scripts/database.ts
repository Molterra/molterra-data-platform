import { randomUUID } from 'node:crypto';
import { demoRewardCents } from '../packages/contracts/demo.ts';
import {
  createOffer, eraseParticipant, migrate, openDatabase, resolveParticipant, retentionAlerts, retentionStatus,
  sweepExpiredSessions, sweepExpiredSignInCodes, sweepRetention, sweepSourceDeliveries,
} from '../packages/db/index.ts';
import { coreApiOrigin } from '../apps/api/core-identity.ts';
import { sourceHealth } from '../packages/db/sources.ts';
import { dispatchNext } from '../packages/analytics/dispatch.ts';
import { posthogSender } from '../packages/analytics/transport.ts';
import { dispatchNextFoundry, foundryOutboxAlerts, foundryOutboxStatus } from '../packages/foundry-sync/dispatch.ts';
import { FoundryDeliveryError, foundryStreamSenderFromEnv } from '../packages/foundry-sync/transport.ts';

class ConfigurationError extends Error {}

async function run() {
  const url = process.env.DATABASE_URL;
  if (!url) throw new ConfigurationError('Set DATABASE_URL to the dedicated development database.');
  const db = openDatabase(url);
  try {
    switch (process.argv[2]) {
      case 'migrate':
        await migrate(db);
        console.log('Consumer database migrations applied.');
        break;
      case 'purge':
      case 'retention': {
        // Exits non-zero on any alert, so the scheduler's failure notification is the alert.
        const sweep = await sweepRetention(db);
        const status = await retentionStatus(db);
        const sessions = await sweepExpiredSessions(db);
        const codes = await sweepExpiredSignInCodes(db);
        const deliveries = await sweepSourceDeliveries(db);
        console.log({ deleted: String(sweep.deleted), late: String(sweep.late), overdue: String(status.overdueRows), expiredSessions: String(sessions), expiredSignInCodes: String(codes), sourceDeliveries: String(deliveries) });
        const alerts = retentionAlerts(status, new Date(), sweep);
        for (const alert of alerts) console.error('Retention alert: ' + alert);
        if (alerts.length) process.exitCode = 1;
        break;
      }
      case 'health':
        console.log(JSON.stringify(await sourceHealth(db, 'square'), null, 2));
        break;
      case 'retention-status': {
        const alerts = retentionAlerts(await retentionStatus(db), new Date());
        for (const alert of alerts) console.error('Retention alert: ' + alert);
        if (alerts.length) process.exitCode = 1;
        else console.log('Retention current.');
        break;
      }
      case 'erase': {
        const participantId = process.argv[3];
        if (!participantId) throw new ConfigurationError('Pass the verified participant ID: erase <participant-uuid>.');
        const result = await eraseParticipant(db, participantId);
        console.log({
          erasedAt: result.erasedAt.toISOString(), contributionsDeleted: result.contributionsDeleted,
          offersDeleted: result.offersDeleted, analyticsEventsDeleted: result.analyticsEventsDeleted,
          ledgerOffersRetained: result.ledgerOffersRetained,
        });
        // Every original offer-scoped ID. Request deletion of these distinct IDs in the consumer PostHog project.
        if (result.analyticsIds.length) console.log('Delete in PostHog:', result.analyticsIds.join(' '));
        break;
      }
      case 'synthetic-offer': {
        // Development only: places one synthetic offer in a Core account's inbox.
        const subject = process.argv[3];
        if (!subject) throw new ConfigurationError('Pass the Core user ID that should receive the synthetic offer.');
        const participantId = await resolveParticipant(db, { issuer: coreApiOrigin(process.env.CORE_API_URL), subject });
        const offer = await createOffer(db, {
          participantId, sourceEventId: randomUUID(), rewardCents: demoRewardCents, expiresAt: new Date(Date.now() + 86_400_000),
        });
        console.log('Synthetic offer created:', offer.id);
        break;
      }
      case 'dispatch': {
        const key = process.env.POSTHOG_CONSUMER_INGEST_KEY;
        if (!key?.startsWith('phc_')) throw new ConfigurationError('Set the dedicated PostHog project ingestion key.');
        const send = posthogSender(key);
        const counts = { sent: 0, deferred: 0 };
        for (let i = 0; i < 100; i++) {
          const result = await dispatchNext(db, send);
          if (result === 'idle') break;
          counts[result]++;
        }
        console.log(counts);
        if (counts.deferred) process.exitCode = 1;
        break;
      }
      case 'foundry-dispatch': {
        const send = foundryStreamSenderFromEnv(process.env);
        const counts = { sent: 0, superseded: 0, deferred: 0 };
        for (let i = 0; i < 100; i++) {
          const result = await dispatchNextFoundry(db, send);
          if (result === 'idle') break;
          counts[result]++;
        }
        console.log(counts);
        if (counts.deferred) process.exitCode = 1;
        break;
      }
      case 'foundry-status': {
        const status = await foundryOutboxStatus(db);
        console.log({
          pendingUpserts: String(status.pendingUpserts),
          pendingDeletes: String(status.pendingDeletes),
          oldestPendingSeconds: String(status.oldestPendingSeconds),
          oldestPendingUpsertSeconds: String(status.oldestPendingUpsertSeconds),
          oldestPendingDeleteSeconds: String(status.oldestPendingDeleteSeconds),
          deferredRows: String(status.deferredRows),
        });
        const alerts = foundryOutboxAlerts(status);
        for (const alert of alerts) console.error('Foundry outbox alert: ' + alert);
        if (alerts.length) process.exitCode = 1;
        break;
      }
      default:
        throw new ConfigurationError('Expected migrate, retention, retention-status, erase, dispatch, foundry-dispatch, foundry-status, synthetic-offer or health.');
    }
  } finally {
    await db.destroy();
  }
}

run().catch((error: unknown) => {
  if (error instanceof FoundryDeliveryError && error.reason === 'invalid_config') {
    error = new ConfigurationError(error.message);
  }
  // Driver messages and connection details can contain private data. Error codes
  // distinguish authentication, connectivity and schema failures without exposing values.
  const code = error && typeof error === 'object' && 'code' in error ? error.code : undefined;
  const safeCode = typeof code === 'string' && /^[A-Z0-9_]{3,24}$/.test(code) ? code : 'UNKNOWN';
  const operation = ['migrate', 'purge', 'retention', 'retention-status', 'erase', 'dispatch', 'foundry-dispatch', 'foundry-status', 'health'].includes(process.argv[2] ?? '') ? process.argv[2] : 'command';
  console.error(error instanceof ConfigurationError ? error.message : 'Consumer ' + operation + ' failed (' + safeCode + ').');
  process.exitCode = 1;
});
