import { migrate, openDatabase, purgeExpiredContributions } from '../packages/db/index.ts';
import { purgeSourceDeliveries, sourceHealth } from '../packages/db/sources.ts';
import { dispatchNext } from '../packages/analytics/dispatch.ts';
import { posthogSender } from '../packages/analytics/transport.ts';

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
        console.log('Expired contributions removed:', String(await purgeExpiredContributions(db)));
        console.log('Source delivery digests removed:', String(await purgeSourceDeliveries(db)));
        break;
      case 'health':
        console.log(JSON.stringify(await sourceHealth(db, 'square'), null, 2));
        break;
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
      default:
        throw new ConfigurationError('Expected migrate, purge, dispatch or health.');
    }
  } finally {
    await db.destroy();
  }
}

run().catch((error: unknown) => {
  // Driver messages and connection details can contain private data. Error codes
  // distinguish authentication, connectivity and schema failures without exposing values.
  const code = error && typeof error === 'object' && 'code' in error ? error.code : undefined;
  const safeCode = typeof code === 'string' && /^[A-Z0-9_]{3,24}$/.test(code) ? code : 'UNKNOWN';
  const operation = ['migrate', 'purge', 'dispatch', 'health'].includes(process.argv[2] ?? '') ? process.argv[2] : 'command';
  console.error(error instanceof ConfigurationError ? error.message : 'Consumer ' + operation + ' failed (' + safeCode + ').');
  process.exitCode = 1;
});
