// Public read helper for other modules (e.g. reports) to query a patient's readings.

import { and, asc, eq, inArray, isNull } from 'drizzle-orm';
import type { Db } from '../../shared/db';
import { readings, readingValues } from './schema';

export interface PatientReadingRecord {
  id: string;
  measuredAt: string;
  values: Record<string, number>;
}

export async function listReadings(db: Db, patientId: string): Promise<PatientReadingRecord[]> {
  const rows = await db
    .select({ id: readings.id, measuredAt: readings.measuredAt })
    .from(readings)
    .where(and(eq(readings.patientId, patientId), isNull(readings.deletedAt)))
    .orderBy(asc(readings.measuredAt));

  if (rows.length === 0) return [];

  const readingIds = rows.map((r) => r.id);
  const valRows = await db
    .select({
      readingId: readingValues.readingId,
      fieldKey: readingValues.fieldKey,
      value: readingValues.value,
    })
    .from(readingValues)
    .where(inArray(readingValues.readingId, readingIds));

  const byReading = new Map<string, Record<string, number>>();
  for (const v of valRows) {
    let map = byReading.get(v.readingId);
    if (!map) {
      map = {};
      byReading.set(v.readingId, map);
    }
    map[v.fieldKey] = v.value;
  }

  return rows.map((r) => ({
    id: r.id,
    measuredAt: r.measuredAt,
    values: byReading.get(r.id) ?? {},
  }));
}
