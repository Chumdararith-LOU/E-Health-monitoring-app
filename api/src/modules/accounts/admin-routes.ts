// Admin: find an account, suspend it, and see or cut its sharing connections.
// Mounted at /admin/users. Connections are only shown one account at a time, never as one list.
// Admin accounts are made with `pnpm --filter @ehealth/api admin:create`, not through the API.

import type { AdminLinkDto, AdminUserDto, AdminUserLinksDto } from '@ehealth/types';
import { and, asc, eq, ilike, ne, or } from 'drizzle-orm';
import { type Request, Router } from 'express';
import { z } from 'zod';
import { requireAuth, requireRole } from '../../shared/auth';
import { type Db, getDb } from '../../shared/db';
import { forbidden, notFound } from '../../shared/errors';
import { validate } from '../../shared/validate';
import { patientLinks, users } from './schema';

export const adminRouter = Router();
adminRouter.use(requireAuth, requireRole('admin'));

function dbOf(req: Request): Db {
  const getter = req.app.locals.getDb as (() => Db) | undefined;
  return (getter ?? getDb)();
}

function toAdminUser(row: typeof users.$inferSelect): AdminUserDto {
  return {
    id: row.id,
    role: row.role,
    nameEn: row.nameEn,
    nameKm: row.nameKm,
    email: row.email,
    phone: row.phone,
    emailVerified: row.emailVerifiedAt !== null,
    suspendedAt: row.suspendedAt,
    createdAt: row.createdAt,
  };
}

async function findUser(db: Db, id: string) {
  const [row] = await db.select().from(users).where(eq(users.id, id));
  if (!row) throw notFound();
  return row;
}

const listQuery = z.object({
  q: z.string().trim().max(100).optional(),
  limit: z.coerce.number().int().min(1).max(200).default(50),
  offset: z.coerce.number().int().min(0).default(0),
});

adminRouter.get('/', validate({ query: listQuery }), async (req, res) => {
  const { q, limit, offset } = req.query as unknown as z.infer<typeof listQuery>;
  // % and _ are wildcards in LIKE: take them literally
  const pattern = q ? `%${q.replace(/[\\%_]/g, '\\$&')}%` : undefined;
  const rows = await dbOf(req)
    .select()
    .from(users)
    .where(
      pattern
        ? or(
            ilike(users.nameEn, pattern),
            ilike(users.nameKm, pattern),
            ilike(users.email, pattern),
            ilike(users.phone, pattern),
          )
        : undefined,
    )
    .orderBy(asc(users.nameEn), asc(users.id))
    .limit(limit)
    .offset(offset);
  res.json({ users: rows.map(toAdminUser) });
});

const changeBody = z
  .object({ suspended: z.boolean().optional(), role: z.literal('user').optional() })
  .refine((body) => body.suspended !== undefined || body.role !== undefined);

adminRouter.patch('/:userId', validate({ body: changeBody }), async (req, res) => {
  const db = dbOf(req);
  const { suspended, role }: z.infer<typeof changeBody> = req.body;
  const row = await findUser(db, req.params.userId as string);
  // also stops an admin locking themself out
  if (row.role === 'admin') {
    throw forbidden('cannot_suspend_admin', 'errors.cannot_suspend_admin');
  }
  const now = new Date().toISOString();
  const [updated] = await db
    .update(users)
    .set({
      ...(suspended === undefined
        ? {}
        : { suspendedAt: suspended ? (row.suspendedAt ?? now) : null }),
      // the only role change an admin can make: take doctor status away
      ...(role === 'user' && row.role === 'doctor' ? { role: 'user' as const } : {}),
      updatedAt: now,
    })
    .where(eq(users.id, row.id))
    .returning();
  res.json(toAdminUser(updated));
});

// The not-yet-removed links on one side of a user, with the person on the other side.
async function linksOf(db: Db, userId: string, side: 'owner' | 'viewer'): Promise<AdminLinkDto[]> {
  const mine = side === 'owner' ? patientLinks.patientId : patientLinks.userId;
  const other = side === 'owner' ? patientLinks.userId : patientLinks.patientId;
  return db
    .select({
      id: patientLinks.id,
      permission: patientLinks.permission,
      status: patientLinks.status,
      createdAt: patientLinks.createdAt,
      person: {
        id: users.id,
        nameEn: users.nameEn,
        nameKm: users.nameKm,
        email: users.email,
        phone: users.phone,
      },
    })
    .from(patientLinks)
    .innerJoin(users, eq(users.id, other))
    .where(and(eq(mine, userId), ne(patientLinks.status, 'revoked')))
    .orderBy(asc(users.nameEn), asc(patientLinks.id));
}

adminRouter.get('/:userId/links', async (req, res) => {
  const db = dbOf(req);
  const row = await findUser(db, req.params.userId as string);
  const body: AdminUserLinksDto = {
    sharesWith: await linksOf(db, row.id, 'owner'),
    hasAccessTo: await linksOf(db, row.id, 'viewer'),
  };
  res.json(body);
});

adminRouter.delete('/:userId/links/:linkId', async (req, res) => {
  const { userId, linkId } = req.params as { userId: string; linkId: string };
  // the link must belong to the account being viewed
  const revoked = await dbOf(req)
    .update(patientLinks)
    .set({ status: 'revoked', updatedAt: new Date().toISOString() })
    .where(
      and(
        eq(patientLinks.id, linkId),
        or(eq(patientLinks.patientId, userId), eq(patientLinks.userId, userId)),
        ne(patientLinks.status, 'revoked'),
      ),
    )
    .returning({ id: patientLinks.id });
  if (revoked.length === 0) throw notFound();
  res.status(204).end();
});
