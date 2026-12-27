import { describe, expect, it } from 'vitest';
import type { OverviewPersonDto } from '@ehealth/types';
import { patientFromOverview, summaryFromOverview } from './overview';

const person = (over: Partial<OverviewPersonDto> = {}): OverviewPersonDto => ({
  person: { id: 'p4', nameEn: 'Meas Sophea', nameKm: 'មាស សុភា', age: 81, conditionsEn: 'High blood pressure', conditionsKm: null },
  isMe: false,
  permission: 'read',
  latest: { measuredAt: '2026-12-18T00:40:00.000Z', values: { systolic: 156, diastolic: 90, pulse: 76, glucose: 115 } },
  recordedToday: false,
  avg7: { systolic: 157.7, diastolic: 92.7, glucose: 105.8 },
  outOfRange7: 6,
  missedDays7: 0,
  needsAttention: true,
  ...over,
});

describe('overview → page data', () => {
  it('turns a person into a patient the pages know', () => {
    const p = patientFromOverview(person());
    expect(p).toMatchObject({ id: 'p4', role: 'patient', nameEn: 'Meas Sophea', age: 81, conditionsEn: 'High blood pressure' });
    expect(p.conditionsKm).toBeUndefined();
  });

  it('keeps the latest reading, the averages and the counts', () => {
    const s = summaryFromOverview(person());
    expect(s.latest?.systolic).toBe(156);
    expect(s.avg7.systolic).toBe(157.7);
    expect(s.outOfRange7).toBe(6);
    expect(s.latestLevel).not.toBe('normal');
  });

  it('puts people who need attention above people who do not', () => {
    const flagged = summaryFromOverview(person());
    const fine = summaryFromOverview(person({ needsAttention: false, outOfRange7: 0 }));
    expect(flagged.attentionScore).toBeGreaterThan(0);
    expect(fine.attentionScore).toBe(0);
  });

  it('handles someone with no readings yet', () => {
    const s = summaryFromOverview(person({ latest: null, avg7: {}, needsAttention: false, outOfRange7: 0 }));
    expect(s.latest).toBeUndefined();
    expect(s.latestLevel).toBeUndefined();
    expect(s.attentionScore).toBe(0);
  });
});
