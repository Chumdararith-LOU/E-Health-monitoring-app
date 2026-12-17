// Sharing your own data with another account, by QR code or by typing the same code (US-03).
//   1. the owner makes a code (shown as a QR and as 6 digits), or a link token to send to someone
//   2. the other person scans, types or opens it, which only creates a pending request
//   3. the owner approves it and picks `read` or `write`
// The owner can change the permission or remove the link at any time; the other person can leave.

import { randomBytes, randomInt } from 'node:crypto';
import type { SharingCodeDto, SharingLinkDto, SharingListDto } from '@ehealth/types';
import { and, asc, eq, gt, isNull, lt, ne, or, sql } from 'drizzle-orm';
import { type Request, Router } from 'express';
import { z } from 'zod';
import { requireAuth } from '../../shared/auth';
import { type Db, getDb } from '../../shared/db';
import { badRequest, conflict, notFound } from '../../shared/errors';
import { validate } from '../../shared/validate';
import { rateLimit } from './rate-limit';
import { inviteCodes, patientLinks, users } from './schema';

export const CODE_TTL_MS = 10 * 60_000; // shown on the spot
export const LINK_TTL_MS = 24 * 60 * 60_000; // sent to someone far away

// The link token is long because it lives for a day: 6 digits could be guessed in that time.
const newSecret = {
  code: () => String(randomInt(0, 1_000_000)).padStart(6, '0'),
  link: () => randomBytes(24).toString('base64url'), // 32 characters
};

export const sharingRouter = Router();
sharingRouter.use(requireAuth);

const createCodeLimit = rateLimit({ windowMs: 60_000, max: 10 });
const redeemLimit = rateLimit({ windowMs: 60_000, max: 10 }); // slows down code guessing

function dbOf(req: Request): Db {
  const getter = req.app.locals.getDb as (() => Db) | undefined;
  return (getter ?? getDb)();
}

const now = () => new Date().toISOString();

// The links on one side of a user, with the person on the other side. Removed links are left out.
async function linksOf(db: Db, userId: string, side: 'owner' | 'viewer', linkId?: string) {
  const mine = side === 'owner' ? patientLinks.patientId : patientLinks.userId;
  const other = side === 'owner' ? patientLinks.userId : patientLinks.patientId;
  const rows = await db
    .select({ link: patientLinks, person: users })
    .from(patientLinks)
    .innerJoin(users, eq(users.id, other))
    .where(
      and(
        eq(mine, userId),
        ne(patientLinks.status, 'revoked'),
        linkId ? eq(patientLinks.id, linkId) : undefined,
      ),
    )
    .orderBy(asc(users.nameEn), asc(patientLinks.id));

  return rows.map(({ link, person }): SharingLinkDto => {
    // Contact details help the owner recognise who is asking. Someone who only sent a
    // request does not get the owner's details until they are approved.
    const showContact = side === 'owner' || link.status === 'active';
    return {
      id: link.id,
      permission: link.permission,
      status: link.status === 'active' ? 'active' : 'pending',
      createdAt: link.createdAt,
      person: {
        id: person.id,
        nameEn: person.nameEn,
        nameKm: person.nameKm,
        email: showContact ? person.email : null,
        phone: showContact ? person.phone : null,
      },
    };
  });
}

sharingRouter.get('/', async (req, res) => {
  const db = dbOf(req);
  const body: SharingListDto = {
    sharedByMe: await linksOf(db, req.user!.id, 'owner'),
    sharedWithMe: await linksOf(db, req.user!.id, 'viewer'),
  };
  res.json(body);
});

const createBody = z
  .object({ kind: z.enum(['code', 'link']).default('code') })
  .default({ kind: 'code' });

// A new code replaces the owner's previous code, and a new link the previous link.
sharingRouter.post('/codes', createCodeLimit, validate({ body: createBody }), async (req, res) => {
  const db = dbOf(req);
  const ownerId = req.user!.id;
  const { kind }: z.infer<typeof createBody> = req.body;
  const sameKind =
    kind === 'code' ? sql`length(${inviteCodes.code}) = 6` : sql`length(${inviteCodes.code}) <> 6`;
  await db
    .delete(inviteCodes)
    .where(or(and(eq(inviteCodes.patientId, ownerId), sameKind), lt(inviteCodes.expiresAt, now())));

  const ttl = kind === 'code' ? CODE_TTL_MS : LINK_TTL_MS;
  const expiresAt = new Date(Date.now() + ttl).toISOString();
  for (let attempt = 0; attempt < 5; attempt++) {
    const code = newSecret[kind]();
    const [row] = await db
      .insert(inviteCodes)
      .values({ code, patientId: ownerId, expiresAt })
      .onConflictDoNothing()
      .returning();
    if (row) {
      const body: SharingCodeDto = { code, expiresAt };
      return res.status(201).json(body);
    }
  }
  throw new Error('could not find a free sharing code');
});

const redeemBody = z.object({
  // the 6 digits, or the token from a link
  code: z
    .string()
    .trim()
    .regex(/^(\d{6}|[A-Za-z0-9_-]{32})$/),
});

sharingRouter.post('/requests', redeemLimit, validate({ body: redeemBody }), async (req, res) => {
  const db = dbOf(req);
  const me = req.user!.id;
  const { code }: z.infer<typeof redeemBody> = req.body;
  const invalid = () => badRequest('invalid_code', 'errors.invalid_code');

  const usable = and(
    eq(inviteCodes.code, code),
    isNull(inviteCodes.usedAt),
    gt(inviteCodes.expiresAt, now()),
  );
  const [found] = await db
    .select({ ownerId: inviteCodes.patientId, suspendedAt: users.suspendedAt })
    .from(inviteCodes)
    .innerJoin(users, eq(users.id, inviteCodes.patientId))
    .where(usable);
  if (!found || found.suspendedAt) throw invalid();
  if (found.ownerId === me) throw badRequest('own_code', 'errors.own_code');

  const pair = and(eq(patientLinks.patientId, found.ownerId), eq(patientLinks.userId, me));
  const [existing] = await db.select().from(patientLinks).where(pair);
  if (existing?.status === 'active') throw conflict('already_linked', 'errors.already_linked');

  // use the code up; if someone else just did, this finds nothing
  const used = await db.update(inviteCodes).set({ usedAt: now() }).where(usable).returning();
  if (used.length === 0) throw invalid();

  let linkId = existing?.id;
  if (!existing) {
    const [row] = await db
      .insert(patientLinks)
      .values({ patientId: found.ownerId, userId: me, status: 'pending' })
      .returning();
    linkId = row.id;
  } else if (existing.status === 'revoked') {
    // asking again after being removed starts over, with read only
    await db
      .update(patientLinks)
      .set({ status: 'pending', permission: 'read', initiatedByPatient: false, updatedAt: now() })
      .where(eq(patientLinks.id, existing.id));
  }

  const [link] = await linksOf(db, me, 'viewer', linkId);
  res.status(201).json(link);
});

const permission = z.enum(['read', 'write']);
const approveBody = z.object({ permission: permission.default('read') });
const changeBody = z.object({ permission });

// Changes a link that `ownerId` owns and that is in `from` status; 404 otherwise.
async function updateOwnLink(
  db: Db,
  ownerId: string,
  linkId: string,
  from: 'pending' | 'active',
  values: { status?: 'active'; permission: 'read' | 'write' },
): Promise<SharingLinkDto> {
  const changed = await db
    .update(patientLinks)
    .set({ ...values, updatedAt: now() })
    .where(
      and(
        eq(patientLinks.id, linkId),
        eq(patientLinks.patientId, ownerId),
        eq(patientLinks.status, from),
      ),
    )
    .returning({ id: patientLinks.id });
  if (changed.length === 0) throw notFound();
  const [link] = await linksOf(db, ownerId, 'owner', linkId);
  return link;
}

sharingRouter.post('/links/:linkId/approve', validate({ body: approveBody }), async (req, res) => {
  const body: z.infer<typeof approveBody> = req.body;
  const link = await updateOwnLink(
    dbOf(req),
    req.user!.id,
    req.params.linkId as string,
    'pending',
    {
      status: 'active',
      permission: body.permission,
    },
  );
  res.json(link);
});

sharingRouter.patch('/links/:linkId', validate({ body: changeBody }), async (req, res) => {
  const body: z.infer<typeof changeBody> = req.body;
  const link = await updateOwnLink(dbOf(req), req.user!.id, req.params.linkId as string, 'active', {
    permission: body.permission,
  });
  res.json(link);
});

// Decline, revoke (owner) or leave (the other person).
sharingRouter.delete('/links/:linkId', async (req, res) => {
  const me = req.user!.id;
  const db = dbOf(req);
  const [link] = await db
    .select()
    .from(patientLinks)
    .where(eq(patientLinks.id, req.params.linkId as string));
  // someone else's link looks the same as a missing one
  if (!link || link.status === 'revoked') throw notFound();
  if (link.patientId !== me && link.userId !== me) throw notFound();
  await db
    .update(patientLinks)
    .set({ status: 'revoked', updatedAt: now() })
    .where(eq(patientLinks.id, link.id));
  res.status(204).end();
});
