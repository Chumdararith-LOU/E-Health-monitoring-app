import { registerAccessChecker } from '../../shared/access';
import type { Db } from '../../shared/db';
import { canViewPatient } from './access';
import { seedAccounts } from './seed';

export { canViewPatient, canWritePatient } from './access';
export { accountsRouter } from './routes';
export { authCodes, doctorNotes, inviteCodes, patientLinks, users } from './schema';

export function startup(db: Db): void {
  registerAccessChecker((user, patientId) => canViewPatient(db, user, patientId));
}

export async function seed(db: Db): Promise<void> {
  await seedAccounts(db);
}
