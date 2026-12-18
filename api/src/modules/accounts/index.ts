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
      .select({ role: users.role, suspendedAt: users.suspendedAt })
      .from(users)
      .where(eq(users.id, user.id));
    if (!row) return user.role; // not in this database (a token from elsewhere): keep what it says
    return row.suspendedAt ? false : row.role;
  });
}

export async function seed(db: Db): Promise<void> {
  await seedAccounts(db);
}
