import { migrate, openDatabase, purgeExpiredContributions } from '../packages/db/index.ts';
import { dispatchNext } from '../packages/analytics/dispatch.ts';
import { posthogSender } from '../packages/analytics/transport.ts';

async function run() {
  const url = process.env.DATABASE_URL;
  if (!url) throw new Error('Set DATABASE_URL to the dedicated development database.');
  const db = openDatabase(url);
  try {
    switch (process.argv[2]) {
      case 'migrate':
        await migrate(db);
        console.log('Consumer database migrations applied.');
        break;
      case 'purge':
        console.log('Expired contributions removed:', String(await purgeExpiredContributions(db)));
        break;
      case 'dispatch': {
        const send = posthogSender(process.env.POSTHOG_CONSUMER_INGEST_KEY ?? '');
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
        throw new Error('Expected migrate, purge or dispatch.');
    }
  } finally {
    await db.destroy();
  }
}

run().catch(() => {
  console.error('Consumer database command failed. Check the command, project credentials, database access and migration state.');
  process.exitCode = 1;
});
