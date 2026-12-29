// The doctor's patient list comes from GET /overview: the server works out the latest reading,
// the 7-day averages and the flags. These helpers turn that answer into what the page already shows.
// (Owner: Phayuk)

import type { OverviewDto, OverviewPersonDto } from '@ehealth/types';
import type { PatientSummary } from '../data/stats';
import { readingLevel } from '../data/ranges';
import type { Reading, User } from '../data/types';
import { apiRequest } from '../lib/api';

export const apiOverview = (token: string, signal?: AbortSignal) =>
  apiRequest<OverviewDto>('/overview', { token, signal });

/** A person who shares with me, as the pages know a user. */
export function patientFromOverview(o: OverviewPersonDto): User {
  return {
    id: o.person.id,
    role: 'patient',
    nameEn: o.person.nameEn,
    nameKm: o.person.nameKm,
    phone: '',
    age: o.person.age ?? undefined,
    conditionsEn: o.person.conditionsEn ?? undefined,
    conditionsKm: o.person.conditionsKm ?? undefined,
  };
}

/** The same numbers `summarize()` works out from readings, taken from the server's answer. */
export function summaryFromOverview(o: OverviewPersonDto): PatientSummary {
  const v = o.latest?.values ?? {};
  const latest: Reading | undefined = o.latest
    ? {
        id: '',
        patientId: o.person.id,
        takenAt: o.latest.measuredAt,
        systolic: v.systolic,
        diastolic: v.diastolic,
        pulse: v.pulse,
        glucose: v.glucose,
        extra: {},
        enteredBy: o.person.id,
        method: 'manual',
      }
    : undefined;
  const latestLevel = latest ? readingLevel(latest) : undefined;
  const flagged = o.needsAttention;
  const attentionScore = flagged
    ? (latestLevel && latestLevel !== 'normal' ? 100 : 0) + o.outOfRange7 * 10 + o.missedDays7 * 8 + 1
    : 0;
  return {
    latest,
    avg7: { systolic: o.avg7.systolic, diastolic: o.avg7.diastolic, glucose: o.avg7.glucose },
    outOfRange7: o.outOfRange7,
    missed7: o.missedDays7,
    latestLevel,
    attentionScore,
  };
}
