import { open, rm } from 'node:fs/promises';
import { isAbsolute, join } from 'node:path';
import { assertPilotEvent, pilotStudyId } from './pilot.ts';

// The rehearsal uses ordinals 1–4. Keep a separate ordinal exclusively for terminal recovery.
export const recoveryAttempt = 5;

export function pilotRecoveryJournal(directory: string | undefined) {
  if (!directory || !isAbsolute(directory)) throw new Error('Set FOUNDRY_PILOT_STATE_DIR to an absolute path on a persistent volume.');

  const stateDirectory = directory;
  async function update(recordId: string, attempt: number, operation: 'reserve' | 'retire') {
    assertPilotEvent({ operation: 'delete', studyId: pilotStudyId, recordId });
    if (!Number.isSafeInteger(attempt) || attempt < 1) throw new Error('Invalid cleanup delivery ordinal.');
    const path = join(stateDirectory, `${recordId}.${attempt}.pending`);
    const parent = await open(stateDirectory, 'r');
    try {
      if (operation === 'reserve') {
        // The filename contains the entire recovery record. Exclusive creation also prevents overwriting another run.
        const marker = await open(path, 'wx', 0o600);
        try { await marker.sync(); } finally { await marker.close(); }
      } else {
        await rm(path, { force: true });
      }
      await parent.sync();
    } finally {
      await parent.close();
    }
  }

  return {
    reserve: (recordId: string) => update(recordId, recoveryAttempt, 'reserve'),
    retire: (recordId: string, attempt: number) => update(recordId, attempt, 'retire'),
  };
}
