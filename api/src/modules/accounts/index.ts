import { eq } from 'drizzle-orm';
import { registerAccessChecker } from '../../shared/access';
import { registerAccountCheck } from '../../shared/auth';
import type { Db } from '../../shared/db';
import { canViewPatient } from './access';
import { users } from './schema';
import { seedAccounts } from './seed';

export { canViewPatient, canWritePatient } from './access';
export { accountsRouter } from './routes';
export { authCodes, doctorNotes, inviteCodes, patientLinks, users } from './schema';

export function startup(db: Db): void {
  registerAccessChecker((user, patientId) => canViewPatient(db, user, patientId));
  registerAccountCheck(async (user) => {
    const [row] = await db
      .select({ suspendedAt: users.suspendedAt })
      .from(users)
      .where(eq(users.id, user.id));
    return !row?.suspendedAt;
  });
}

export async function seed(db: Db): Promise<void> {
  await seedAccounts(db);
}
