// "Who can I see?": me, plus everyone who shares their data with me, each with their newest
// reading and a few flags. The phone's Home and a doctor's patient list both use this one answer.
// Reads the readings tables through the readings module's index; it never writes to them.

import type { OverviewDto, OverviewPersonDto } from '@ehealth/types';
import { and, asc, desc, eq, gte, inArray, isNull, min } from 'drizzle-orm';
import { type Request, Router } from 'express';
import { requireAuth } from '../../shared/auth';
import { type Db, getDb } from '../../shared/db';
import { customFields, readings, readingValues } from '../readings';
import { patientLinks, users } from './schema';

export const overviewRouter = Router();

const DAY_MS = 24 * 60 * 60 * 1000;
const TIME_ZONE = 'Asia/Phnom_Penh';
const WINDOW_DAYS = 7;

// A needs-attention person: the latest reading is out of range, or 3 or more of the last 7
// days' readings are, or 2 or more of the last 7 days were missed.
const ATTENTION_OUT_OF_RANGE = 3;
const ATTENTION_MISSED = 2;

const dayKey = (date: Date) =>
  new Intl.DateTimeFormat('en-CA', {
    timeZone: TIME_ZONE,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(date);

function dbOf(req: Request): Db {
  const getter = req.app.locals.getDb as (() => Db) | undefined;
  return (getter ?? getDb)();
}

type Ranges = Record<string, { min: number | null; max: number | null }>;

function outOfRange(values: Record<string, number>, ranges: Ranges): boolean {
  return Object.entries(values).some(([field, value]) => {
    const range = ranges[field];
    return (
      Boolean(range) &&
      ((range.min !== null && value < range.min) || (range.max !== null && value > range.max))
    );
  });
}

async function valuesOf(
  db: Db,
  readingIds: string[],
): Promise<Map<string, Record<string, number>>> {
  const byReading = new Map<string, Record<string, number>>();
  if (readingIds.length === 0) return byReading;
  const rows = await db
    .select({
      readingId: readingValues.readingId,
      fieldKey: readingValues.fieldKey,
      value: readingValues.value,
    })
    .from(readingValues)
    .where(inArray(readingValues.readingId, readingIds));
  for (const row of rows) {
    const values = byReading.get(row.readingId) ?? {};
    values[row.fieldKey] = row.value;
    byReading.set(row.readingId, values);
  }
  return byReading;
}

export async function buildOverview(
  db: Db,
  userId: string,
  now = new Date(),
): Promise<OverviewDto> {
  // 1. me, and the people who share with me
  const shared = await db
    .select({ ownerId: patientLinks.patientId, permission: patientLinks.permission })
    .from(patientLinks)
    .where(and(eq(patientLinks.userId, userId), eq(patientLinks.status, 'active')));
  const permissionOf = new Map<string, 'self' | 'read' | 'write'>([[userId, 'self']]);
  for (const link of shared) permissionOf.set(link.ownerId, link.permission);
  const ids = [...permissionOf.keys()];

  const people = await db.select().from(users).where(inArray(users.id, ids));

  // 2. what counts as normal
  const ranges: Ranges = {};
  for (const field of await db
    .select({ id: customFields.id, min: customFields.normalMin, max: customFields.normalMax })
    .from(customFields)) {
    if (field.min !== null || field.max !== null)
      ranges[field.id] = { min: field.min, max: field.max };
  }

  // 3. readings: the last week, the newest ever, and the day each person started
  const days = Array.from({ length: WINDOW_DAYS }, (_, i) =>
    dayKey(new Date(now.getTime() - i * DAY_MS)),
  );
  const today = days[0];
  const notDeleted = isNull(readings.deletedAt);
  const recent = await db
    .select({ id: readings.id, patientId: readings.patientId, measuredAt: readings.measuredAt })
    .from(readings)
    .where(
      and(
        inArray(readings.patientId, ids),
        notDeleted,
        gte(
          readings.measuredAt,
          new Date(now.getTime() - (WINDOW_DAYS + 1) * DAY_MS).toISOString(),
        ),
      ),
    )
    .orderBy(asc(readings.measuredAt));
  const newest = await db
    .selectDistinctOn([readings.patientId], {
      id: readings.id,
      patientId: readings.patientId,
      measuredAt: readings.measuredAt,
    })
    .from(readings)
    .where(and(inArray(readings.patientId, ids), notDeleted))
    .orderBy(readings.patientId, desc(readings.measuredAt));
  const firsts = await db
    .select({ patientId: readings.patientId, first: min(readings.measuredAt) })
    .from(readings)
    .where(and(inArray(readings.patientId, ids), notDeleted))
    .groupBy(readings.patientId);

  const values = await valuesOf(db, [...new Set([...recent, ...newest].map((r) => r.id))]);
  const newestOf = new Map(newest.map((r) => [r.patientId, r]));
  const firstDayOf = new Map(
    firsts.filter((f) => f.first).map((f) => [f.patientId, dayKey(new Date(f.first as string))]),
  );

  // 4. one row per person
  const rows: OverviewPersonDto[] = people.map((person) => {
    const mine = recent.filter(
      (r) => r.patientId === person.id && days.includes(dayKey(new Date(r.measuredAt))),
    );
    const last = newestOf.get(person.id);
    const latest = last ? { measuredAt: last.measuredAt, values: values.get(last.id) ?? {} } : null;

    const sums: Record<string, { total: number; n: number }> = {};
    let outOfRange7 = 0;
    for (const reading of mine) {
      const v = values.get(reading.id) ?? {};
      if (outOfRange(v, ranges)) outOfRange7 += 1;
      for (const [field, value] of Object.entries(v)) {
        const sum = (sums[field] ??= { total: 0, n: 0 });
        sum.total += value;
        sum.n += 1;
      }
    }
    const avg7 = Object.fromEntries(
      Object.entries(sums).map(([field, s]) => [field, Math.round((s.total / s.n) * 10) / 10]),
    );

    // days without a reading, from the day they started, not counting today (it is not over)
    const recordedDays = new Set(mine.map((r) => dayKey(new Date(r.measuredAt))));
    const started = firstDayOf.get(person.id);
    const missedDays7 = started
      ? days.slice(1).filter((day) => day >= started && !recordedDays.has(day)).length
      : 0;

    const needsAttention =
      latest !== null &&
      ((latest && outOfRange(latest.values, ranges)) ||
        outOfRange7 >= ATTENTION_OUT_OF_RANGE ||
        missedDays7 >= ATTENTION_MISSED);

    return {
      person: {
        id: person.id,
        nameEn: person.nameEn,
        nameKm: person.nameKm,
        age: person.age,
        conditionsEn: person.conditionsEn,
        conditionsKm: person.conditionsKm,
      },
      isMe: person.id === userId,
      permission: permissionOf.get(person.id) ?? 'read',
      latest,
      recordedToday: recordedDays.has(today),
      avg7,
      outOfRange7,
      missedDays7,
      needsAttention,
    };
  });

  // attention first, then the newest data, people with no data last
  rows.sort(
    (a, b) =>
      Number(b.needsAttention) - Number(a.needsAttention) ||
      (b.latest?.measuredAt ?? '').localeCompare(a.latest?.measuredAt ?? '') ||
      a.person.nameEn.localeCompare(b.person.nameEn),
  );
  return { people: rows };
}

overviewRouter.get('/', requireAuth, async (req, res) => {
  res.json(await buildOverview(dbOf(req), req.user!.id));
});
