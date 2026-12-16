// Who may see or log a person's health data. The owner of the data is `patientId`.
//   view:  the owner, an admin, or anyone with an active link
//   write: the owner, an admin, or an active link with `write` permission

import type { AuthUser } from '@ehealth/types';
import { and, eq } from 'drizzle-orm';
import type { Db } from '../../shared/db';
import { patientLinks } from './schema';

async function activeLink(db: Db, ownerId: string, userId: string) {
  const [link] = await db
    .select({ permission: patientLinks.permission })
    .from(patientLinks)
    .where(
      and(
        eq(patientLinks.patientId, ownerId),
        eq(patientLinks.userId, userId),
        eq(patientLinks.status, 'active'),
      ),
    );
  return link;
}

const isOwnerOrAdmin = (user: AuthUser, patientId: string) =>
  user.role === 'admin' || user.id === patientId;

export async function canViewPatient(db: Db, user: AuthUser, patientId: string): Promise<boolean> {
  return isOwnerOrAdmin(user, patientId) || Boolean(await activeLink(db, patientId, user.id));
}

export async function canWritePatient(db: Db, user: AuthUser, patientId: string): Promise<boolean> {
  if (isOwnerOrAdmin(user, patientId)) return true;
  return (await activeLink(db, patientId, user.id))?.permission === 'write';
}
