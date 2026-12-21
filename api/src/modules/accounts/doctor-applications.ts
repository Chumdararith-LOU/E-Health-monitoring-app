// Becoming a doctor: send a licence photo or PDF, an admin reviews it.
//   user:  POST /doctor-applications?licenseNo=...   (the file as the request body)
//          GET  /doctor-applications/mine
//   admin: GET  /admin/doctor-applications[?status=]
//          GET  /admin/doctor-applications/:id/document
//          POST /admin/doctor-applications/:id/approve | /reject

import type { AdminDoctorApplicationDto, DoctorApplicationDto } from '@ehealth/types';
import { and, asc, desc, eq } from 'drizzle-orm';
import express, { type Request, Router } from 'express';
import { z } from 'zod';
import { requireAuth, requireRole } from '../../shared/auth';
import { type Db, getDb } from '../../shared/db';
import { badRequest, conflict, forbidden, notFound } from '../../shared/errors';
import { newId } from '../../shared/ids';
import { validate } from '../../shared/validate';
import { getDocumentStore } from './documents';
import { rateLimit } from './rate-limit';
import { doctorApplications, users } from './schema';

export const MAX_DOCUMENT_BYTES = 5 * 1024 * 1024;
const DOCUMENT_TYPES = ['image/jpeg', 'image/png', 'application/pdf'];

function dbOf(req: Request): Db {
  const getter = req.app.locals.getDb as (() => Db) | undefined;
  return (getter ?? getDb)();
}

// What the bytes really are, whatever the request says they are.
export function detectDocumentType(bytes: Buffer): string | null {
  const starts = (...head: number[]) => head.every((byte, i) => bytes[i] === byte);
  if (starts(0xff, 0xd8, 0xff)) return 'image/jpeg';
  if (starts(0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a)) return 'image/png';
  if (starts(0x25, 0x50, 0x44, 0x46, 0x2d)) return 'application/pdf'; // %PDF-
  return null;
}

type Row = typeof doctorApplications.$inferSelect;

function toDto(row: Row): DoctorApplicationDto {
  return {
    id: row.id,
    status: row.status,
    licenseNo: row.licenseNo,
    createdAt: row.createdAt,
    reviewedAt: row.reviewedAt,
    rejectReason: row.rejectReason,
  };
}

// ---- the applicant ----

export const doctorApplicationsRouter = Router();

const submitQuery = z.object({ licenseNo: z.string().trim().min(3).max(50) });
const submitLimit = rateLimit({ windowMs: 60_000, max: 5 });

doctorApplicationsRouter.post(
  '/',
  requireAuth,
  submitLimit,
  // the file is the whole body; anything bigger than the limit is refused with 413
  express.raw({ type: DOCUMENT_TYPES, limit: MAX_DOCUMENT_BYTES }),
  validate({ query: submitQuery }),
  async (req, res) => {
    const db = dbOf(req);
    const me = req.user!;
    const { licenseNo } = req.query as unknown as z.infer<typeof submitQuery>;

    if (me.role === 'admin') throw forbidden();
    if (me.role === 'doctor') throw conflict('already_doctor', 'errors.already_doctor');

    const bytes = req.body as unknown;
    if (!Buffer.isBuffer(bytes) || bytes.length === 0) {
      throw badRequest('unsupported_document', 'errors.unsupported_document');
    }
    const mime = detectDocumentType(bytes);
    if (!mime || mime !== req.headers['content-type']?.split(';')[0].trim()) {
      throw badRequest('unsupported_document', 'errors.unsupported_document');
    }

    const [open] = await db
      .select({ id: doctorApplications.id })
      .from(doctorApplications)
      .where(and(eq(doctorApplications.userId, me.id), eq(doctorApplications.status, 'pending')));
    if (open) throw conflict('application_pending', 'errors.application_pending');

    const id = newId();
    const store = getDocumentStore();
    await store.put(id, bytes, mime);
    try {
      const [row] = await db
        .insert(doctorApplications)
        .values({
          id,
          userId: me.id,
          licenseNo,
          documentKey: id,
          documentMime: mime,
          documentSize: bytes.length,
        })
        .returning();
      res.status(201).json(toDto(row));
    } catch (error) {
      await store.delete(id); // no row, so no file either
      if ((error as { code?: string }).code === '23505') {
        throw conflict('application_pending', 'errors.application_pending');
      }
      throw error;
    }
  },
);

doctorApplicationsRouter.get('/mine', requireAuth, async (req, res) => {
  const [row] = await dbOf(req)
    .select()
    .from(doctorApplications)
    .where(eq(doctorApplications.userId, req.user!.id))
    .orderBy(desc(doctorApplications.createdAt))
    .limit(1);
  res.json({ application: row ? toDto(row) : null });
});

// ---- the admin ----

export const adminApplicationsRouter = Router();
adminApplicationsRouter.use(requireAuth, requireRole('admin'));

const listQuery = z.object({
  status: z.enum(['pending', 'approved', 'rejected']).default('pending'),
});

adminApplicationsRouter.get('/', validate({ query: listQuery }), async (req, res) => {
  const { status } = req.query as unknown as z.infer<typeof listQuery>;
  const rows = await dbOf(req)
    .select({ application: doctorApplications, applicant: users })
    .from(doctorApplications)
    .innerJoin(users, eq(users.id, doctorApplications.userId))
    .where(eq(doctorApplications.status, status))
    .orderBy(asc(doctorApplications.createdAt));
  const applications: AdminDoctorApplicationDto[] = rows.map(({ application, applicant }) => ({
    ...toDto(application),
    documentMime: application.documentMime,
    documentSize: application.documentSize,
    applicant: {
      id: applicant.id,
      nameEn: applicant.nameEn,
      nameKm: applicant.nameKm,
      email: applicant.email,
      phone: applicant.phone,
    },
  }));
  res.json({ applications });
});

async function findApplication(db: Db, id: string): Promise<Row> {
  const [row] = await db.select().from(doctorApplications).where(eq(doctorApplications.id, id));
  if (!row) throw notFound();
  return row;
}

// The licence is private: no caching, no guessing the type, nothing but the admin's own request.
adminApplicationsRouter.get('/:id/document', async (req, res) => {
  const row = await findApplication(dbOf(req), req.params.id as string);
  const bytes = await getDocumentStore().get(row.documentKey);
  if (!bytes) throw notFound();
  res
    .set({
      'Content-Type': row.documentMime,
      'Content-Disposition': 'inline; filename="document"',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      'Content-Security-Policy': "default-src 'none'",
    })
    .send(bytes);
});

const rejectBody = z.object({ reason: z.string().trim().min(1).max(500) });

async function decide(
  req: Request,
  values: { status: 'approved' | 'rejected'; rejectReason: string | null },
): Promise<AdminDoctorApplicationDto['status']> {
  const db = dbOf(req);
  const now = new Date().toISOString();
  const row = await findApplication(db, req.params.id as string);
  if (row.status !== 'pending') throw conflict('already_reviewed', 'errors.already_reviewed');

  await db.transaction(async (tx) => {
    const done = await tx
      .update(doctorApplications)
      .set({ ...values, reviewedBy: req.user!.id, reviewedAt: now, updatedAt: now })
      .where(and(eq(doctorApplications.id, row.id), eq(doctorApplications.status, 'pending')))
      .returning({ id: doctorApplications.id });
    if (done.length === 0) throw conflict('already_reviewed', 'errors.already_reviewed');
    if (values.status === 'approved') {
      await tx
        .update(users)
        .set({ role: 'doctor', updatedAt: now })
        .where(and(eq(users.id, row.userId), eq(users.role, 'user')));
    }
  });
  return values.status;
}

adminApplicationsRouter.post('/:id/approve', async (req, res) => {
  await decide(req, { status: 'approved', rejectReason: null });
  res.status(204).end();
});

adminApplicationsRouter.post('/:id/reject', validate({ body: rejectBody }), async (req, res) => {
  const { reason }: z.infer<typeof rejectBody> = req.body;
  await decide(req, { status: 'rejected', rejectReason: reason });
  res.status(204).end();
});
