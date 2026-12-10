import { createHostedPilot } from '../packages/foundry-sync/hosted.ts';
import { recoverPilotDeletion, runPilot, withPilotSchema } from '../packages/foundry-sync/rehearsal.ts';
import { pilotRecoveryJournal } from '../packages/foundry-sync/recovery-journal.ts';
import { hostedPilotLogicFromEnv } from '../packages/foundry-sync/summary.ts';

async function main() {
  const args = process.argv.slice(2);
  if (args.length === 3 && args[0] === '--recover-delete') {
    const directory = process.env.FOUNDRY_PILOT_STATE_DIR;
    await recoverPilotDeletion(createHostedPilot(), args[1], Number(args[2]), directory ? pilotRecoveryJournal(directory) : undefined);
    console.log('Foundry confirmed the terminal delete and zero active groceries records for this fixture.');
    return;
  }
  if (args.length > 1 || (args.length === 1 && args[0] !== '--hosted')) {
    throw new Error('Usage: npm run foundry:pilot [-- --hosted | -- --recover-delete <recordId> <cleanupAttempt>]');
  }
  const hosted = args[0] === '--hosted'
    ? { ...createHostedPilot(), logic: hostedPilotLogicFromEnv(), journal: pilotRecoveryJournal(process.env.FOUNDRY_PILOT_STATE_DIR) }
    : undefined;
  const url = process.env.FOUNDRY_PILOT_DATABASE_URL;
  if (!url) throw new Error('Set FOUNDRY_PILOT_DATABASE_URL to a disposable PostgreSQL 16 database.');
  const result = await withPilotSchema(url, db => runPilot(db, hosted));
  console.log(JSON.stringify(result, null, 2));
}

main().catch((error: unknown) => {
  // Invalid URL errors include the input as an extra property. Print only the message.
  console.error(error instanceof Error ? error.message : 'The synthetic pilot failed.');
  process.exitCode = 1;
});
