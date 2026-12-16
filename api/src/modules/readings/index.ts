import type { Db } from '../../shared/db';
import { ensureBuiltInFields, seedReadings } from './seed';

export { listReadings, type PatientReadingRecord } from './queries';
export { readingsRouter } from './routes';
export { customFields, readings, readingValues, reminders } from './schema';

export async function startup(db: Db): Promise<void> {
  await ensureBuiltInFields(db);
}

export async function seed(db: Db): Promise<void> {
  await seedReadings(db);
}
