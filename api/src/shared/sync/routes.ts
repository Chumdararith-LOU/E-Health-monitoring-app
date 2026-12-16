// Offline-first synchronization endpoints for the Flutter mobile app (SQLite -> PostgreSQL).
// Imports module tables only via each module's public index.ts.

import type {
  AuthUser,
  SyncDoctorNoteDto,
  SyncPatientLinkDto,
  SyncPullResponse,
  SyncPushResponse,
  SyncReadingDto,
  SyncRejectedItem,
  SyncReminderDto,
  SyncUserDto,
} from '@ehealth/types';
import { and, eq, gt, inArray } from 'drizzle-orm';
import { type Request, Router } from 'express';
import { z } from 'zod';
import { doctorNotes, patientLinks, users } from '../../modules/accounts';
import { customFields, readings, readingValues, reminders } from '../../modules/readings';
import { canView } from '../access';
import { requireAuth } from '../auth';
import { type Db, getDb } from '../db';
import { validate } from '../validate';

export const syncRouter = Router();

function dbOf(req: Request): Db {
  const getter = req.app.locals.getDb as (() => Db) | undefined;
  return (getter ?? getDb)();
}

function canWritePatientReading(user: AuthUser, patientId: string): boolean {
  if (user.role === 'admin') return true;
  if (user.role === 'patient') return user.id === patientId;
  return user.role === 'caretaker';
}

function canModifyExistingReading(user: AuthUser, patientId: string, enteredBy: string): boolean {
  if (user.role === 'admin') return true;
  if (user.role === 'patient') return user.id === patientId;
  return user.role === 'caretaker' && enteredBy === user.id;
}

async function validateSyncValues(
  db: Db,
  values: Record<string, number>,
  existingKeys: ReadonlySet<string>,
): Promise<boolean> {
  const keys = Object.keys(values);
  if (keys.length === 0) return false;

  const fieldRows = await db.select().from(customFields).where(inArray(customFields.id, keys));
  const fieldMap = new Map(fieldRows.map((f) => [f.id, f]));

  for (const key of keys) {
    const field = fieldMap.get(key);
    if (!field || (!field.active && !existingKeys.has(key))) return false;
    const v = values[key];
    if (!Number.isFinite(v) || v < field.minValue || v > field.maxValue) return false;
  }

  const hasSys = Object.prototype.hasOwnProperty.call(values, 'systolic');
  const hasDia = Object.prototype.hasOwnProperty.call(values, 'diastolic');
  if (hasSys !== hasDia) return false;
  if (hasSys && hasDia && values.systolic <= values.diastolic) return false;

  return true;
}

const syncReadingPushSchema = z.object({
  id: z.string().trim().min(1).max(128),
  patientId: z.string().trim().min(1).max(128),
  measuredAt: z.string().datetime({ offset: true }),
  method: z.enum(['manual', 'ocr']).default('manual'),
  note: z.string().max(1000).nullable().optional(),
  photoUri: z.string().max(500).nullable().optional(),
  photoStatus: z.enum(['pending', 'accepted', 'rejected']).nullable().optional(),
  values: z.record(z.string().min(1).max(64), z.number().finite()),
  createdAt: z.string().datetime({ offset: true }).optional(),
  updatedAt: z.string().datetime({ offset: true }),
  deletedAt: z.string().datetime({ offset: true }).nullable().optional(),
});

const syncReminderPushSchema = z.object({
  patientId: z.string().trim().min(1).max(128),
  enabled: z.boolean(),
  minutesAfterMidnight: z.number().int().min(0).max(1439),
  updatedAt: z.string().datetime({ offset: true }),
});

const syncPushBodySchema = z.object({
  readings: z.array(syncReadingPushSchema).max(200),
  reminders: z.array(syncReminderPushSchema).max(50).optional(),
});

syncRouter.post(
  '/sync/push',
  requireAuth,
  validate({ body: syncPushBodySchema }),
  async (req, res) => {
    const user = req.user!;
    const db = dbOf(req);
    const body = req.body as z.infer<typeof syncPushBodySchema>;

    const acceptedReadingIds: string[] = [];
    const rejectedReadings: SyncRejectedItem[] = [];
    const acceptedReminderPatientIds: string[] = [];
    const rejectedReminders: SyncRejectedItem[] = [];

    for (const item of body.readings) {
      if (!(await canView(user, item.patientId)) || !canWritePatientReading(user, item.patientId)) {
        rejectedReadings.push({ id: item.id, code: 'forbidden', messageKey: 'errors.forbidden' });
        continue;
      }

      const [existing] = await db.select().from(readings).where(eq(readings.id, item.id));
      if (existing) {
        if (
          existing.patientId !== item.patientId ||
          !canModifyExistingReading(user, item.patientId, existing.enteredBy)
        ) {
          rejectedReadings.push({ id: item.id, code: 'forbidden', messageKey: 'errors.forbidden' });
          continue;
        }
        // Last-Write-Wins: keep server copy if it is newer, still mark client id synced.
        if (existing.updatedAt > item.updatedAt) {
          acceptedReadingIds.push(item.id);
          continue;
        }
      }

      const isDelete = item.deletedAt != null;
      if (!isDelete) {
        const existingValRows = existing
          ? await db
              .select({ fieldKey: readingValues.fieldKey })
              .from(readingValues)
              .where(eq(readingValues.readingId, item.id))
          : [];
        const existingKeys = new Set(existingValRows.map((r) => r.fieldKey));
        const valid = await validateSyncValues(db, item.values, existingKeys);
        if (!valid) {
          rejectedReadings.push({
            id: item.id,
            code: 'validation_failed',
            messageKey: 'errors.validation_failed',
          });
          continue;
        }
      }

      await db.transaction(async (tx) => {
        await tx
          .insert(readings)
          .values({
            id: item.id,
            patientId: item.patientId,
            enteredBy: existing?.enteredBy ?? user.id,
            measuredAt: item.measuredAt,
            method: item.method,
            note: item.note ?? null,
            photoUri: item.photoUri ?? null,
            photoStatus: item.photoStatus ?? null,
            createdAt: item.createdAt ?? existing?.createdAt ?? item.updatedAt,
            updatedAt: item.updatedAt,
            deletedAt: item.deletedAt ?? null,
          })
          .onConflictDoUpdate({
            target: readings.id,
            set: {
              measuredAt: item.measuredAt,
              method: item.method,
              note: item.note ?? null,
              photoUri: item.photoUri ?? null,
              photoStatus: item.photoStatus ?? null,
              updatedAt: item.updatedAt,
              deletedAt: item.deletedAt ?? null,
            },
          });

        if (!isDelete) {
          await tx.delete(readingValues).where(eq(readingValues.readingId, item.id));
          await tx.insert(readingValues).values(
            Object.entries(item.values).map(([fieldKey, value]) => ({
              readingId: item.id,
              fieldKey,
              value,
            })),
          );
        }
      });

      acceptedReadingIds.push(item.id);
    }

    for (const rem of body.reminders ?? []) {
      if (!(await canView(user, rem.patientId)) || !canWritePatientReading(user, rem.patientId)) {
        rejectedReminders.push({
          id: rem.patientId,
          code: 'forbidden',
          messageKey: 'errors.forbidden',
        });
        continue;
      }

      const [existing] = await db
        .select()
        .from(reminders)
        .where(eq(reminders.patientId, rem.patientId));
      if (existing && existing.updatedAt > rem.updatedAt) {
        acceptedReminderPatientIds.push(rem.patientId);
        continue;
      }

      await db
        .insert(reminders)
        .values({
          patientId: rem.patientId,
          enabled: rem.enabled,
          minutesAfterMidnight: rem.minutesAfterMidnight,
          updatedAt: rem.updatedAt,
        })
        .onConflictDoUpdate({
          target: reminders.patientId,
          set: {
            enabled: rem.enabled,
            minutesAfterMidnight: rem.minutesAfterMidnight,
            updatedAt: rem.updatedAt,
          },
        });

      acceptedReminderPatientIds.push(rem.patientId);
    }

    const response: SyncPushResponse = {
      serverTime: new Date().toISOString(),
      acceptedReadingIds,
      rejectedReadings,
      acceptedReminderPatientIds,
      rejectedReminders,
    };
    res.json(response);
  },
);

const syncPullQuerySchema = z.object({
  since: z.string().datetime({ offset: true }).optional(),
});

syncRouter.get(
  '/sync/pull',
  requireAuth,
  validate({ query: syncPullQuerySchema }),
  async (req, res) => {
    const user = req.user!;
    const db = dbOf(req);
    const { since } = req.query as { since?: string };
    const serverTime = new Date().toISOString();

    let accessiblePatientIds: string[] = [];
    let revokedPatientIds: string[] = [];

    if (user.role === 'admin') {
      const allPatients = await db
        .select({ id: users.id })
        .from(users)
        .where(eq(users.role, 'patient'));
      accessiblePatientIds = allPatients.map((p) => p.id);
    } else if (user.role === 'patient') {
      accessiblePatientIds = [user.id];
    } else {
      const userLinks = await db
        .select()
        .from(patientLinks)
        .where(eq(patientLinks.userId, user.id));
      accessiblePatientIds = userLinks
        .filter((l) => l.status === 'active')
        .map((l) => l.patientId);
      revokedPatientIds = userLinks
        .filter((l) => l.status === 'revoked')
        .map((l) => l.patientId);
    }

    const userIdsToFetch = Array.from(new Set([user.id, ...accessiblePatientIds]));
    const userRows =
      userIdsToFetch.length > 0
        ? await db
            .select()
            .from(users)
            .where(
              since
                ? and(inArray(users.id, userIdsToFetch), gt(users.updatedAt, since))
                : inArray(users.id, userIdsToFetch),
            )
        : [];

    const linkRows =
      user.role === 'patient'
        ? await db
            .select()
            .from(patientLinks)
            .where(
              since
                ? and(eq(patientLinks.patientId, user.id), gt(patientLinks.updatedAt, since))
                : eq(patientLinks.patientId, user.id),
            )
        : await db
            .select()
            .from(patientLinks)
            .where(
              since
                ? and(eq(patientLinks.userId, user.id), gt(patientLinks.updatedAt, since))
                : eq(patientLinks.userId, user.id),
            );

    const fieldRows = await db
      .select()
      .from(customFields)
      .where(since ? gt(customFields.updatedAt, since) : undefined);

    const readingRows =
      accessiblePatientIds.length > 0
        ? await db
            .select()
            .from(readings)
            .where(
              since
                ? and(
                    inArray(readings.patientId, accessiblePatientIds),
                    gt(readings.updatedAt, since),
                  )
                : inArray(readings.patientId, accessiblePatientIds),
            )
        : [];

    const readingIds = readingRows.map((r) => r.id);
    const valRows =
      readingIds.length > 0
        ? await db
            .select()
            .from(readingValues)
            .where(inArray(readingValues.readingId, readingIds))
        : [];
    const valsByReading = new Map<string, Record<string, number>>();
    for (const v of valRows) {
      let rec = valsByReading.get(v.readingId);
      if (!rec) {
        rec = {};
        valsByReading.set(v.readingId, rec);
      }
      rec[v.fieldKey] = v.value;
    }

    const noteRows =
      accessiblePatientIds.length > 0
        ? await db
            .select()
            .from(doctorNotes)
            .where(
              since
                ? and(
                    inArray(doctorNotes.patientId, accessiblePatientIds),
                    gt(doctorNotes.createdAt, since),
                  )
                : inArray(doctorNotes.patientId, accessiblePatientIds),
            )
        : [];

    const reminderRows =
      accessiblePatientIds.length > 0
        ? await db
            .select()
            .from(reminders)
            .where(
              since
                ? and(
                    inArray(reminders.patientId, accessiblePatientIds),
                    gt(reminders.updatedAt, since),
                  )
                : inArray(reminders.patientId, accessiblePatientIds),
            )
        : [];

    const payload: SyncPullResponse = {
      serverTime,
      revokedPatientIds,
      users: userRows.map(
        (u): SyncUserDto => ({
          id: u.id,
          role: u.role,
          nameEn: u.nameEn,
          nameKm: u.nameKm,
          phone: u.phone,
          age: u.age,
          conditionsEn: u.conditionsEn,
          conditionsKm: u.conditionsKm,
          updatedAt: u.updatedAt,
        }),
      ),
      links: linkRows.map(
        (l): SyncPatientLinkDto => ({
          id: l.id,
          patientId: l.patientId,
          userId: l.userId,
          relation: l.relation,
          status: l.status,
          initiatedByPatient: l.initiatedByPatient,
          createdAt: l.createdAt,
          updatedAt: l.updatedAt,
        }),
      ),
      customFields: fieldRows.map((f) => ({
        id: f.id,
        nameEn: f.nameEn,
        nameKm: f.nameKm,
        unit: f.unit,
        decimals: f.decimals,
        minValue: f.minValue,
        maxValue: f.maxValue,
        normalMin: f.normalMin,
        normalMax: f.normalMax,
        builtIn: f.builtIn,
        active: f.active,
        usedCount: 0,
      })),
      readings: readingRows.map(
        (r): SyncReadingDto => ({
          id: r.id,
          patientId: r.patientId,
          enteredBy: r.enteredBy,
          measuredAt: r.measuredAt,
          method: r.method,
          note: r.note,
          photoUri: r.photoUri,
          photoStatus: r.photoStatus,
          values: valsByReading.get(r.id) ?? {},
          createdAt: r.createdAt,
          updatedAt: r.updatedAt,
          deletedAt: r.deletedAt,
        }),
      ),
      doctorNotes: noteRows.map(
        (n): SyncDoctorNoteDto => ({
          id: n.id,
          patientId: n.patientId,
          authorId: n.authorId,
          text: n.text,
          createdAt: n.createdAt,
          deletedAt: n.deletedAt,
        }),
      ),
      reminders: reminderRows.map(
        (r): SyncReminderDto => ({
          patientId: r.patientId,
          enabled: r.enabled,
          minutesAfterMidnight: r.minutesAfterMidnight,
          updatedAt: r.updatedAt,
        }),
      ),
    };

    res.json(payload);
  },
);
