import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createApp } from '../../app';
import { runSeeds, runStartups } from '../index';
import { signToken } from '../../shared/auth';
import { closeDb, createDb, type Db, runMigrations } from '../../shared/db';
import { devUsers } from '../../shared/dev/dev-users';

let db: Db;
let app: ReturnType<typeof createApp>;

const P1 = 'p1'; // seeded demo patient, linked to devUsers.doctor
const url = (patientId: string, query = '') => `/api/v1/patients/${patientId}/summary${query}`;
const seriesUrl = (patientId: string, query = '') => `/api/v1/patients/${patientId}/series${query}`;
const readingsUrl = (patientId: string) => `/api/v1/patients/${patientId}/readings`;
const asDoctor = async () => `Bearer ${await signToken(devUsers.doctor)}`;

beforeAll(async () => {
  db = createDb(':memory:');
  await runMigrations(db);
  await runStartups(db);
  await runSeeds(db);
  app = createApp(() => db);
});

afterAll(async () => {
  await closeDb(db);
});

describe('T88 (#87): 90-day reports performance & accuracy', () => {
  it('serves summary and 4 vital series for a seeded patient within the latency budget', async () => {
    const token = await asDoctor();

    const t0 = performance.now();
    const summary = await request(app).get(url(P1, '?days=90')).set('Authorization', token);
    const t1 = performance.now();
    expect(summary.status).toBe(200);
    expect(t1 - t0).toBeLessThan(2000);

    const byField = new Map(
      (summary.body.fields as Array<{ fieldKey: string; min: number; avg: number; max: number; count: number }>)
        .map((f) => [f.fieldKey, f]),
    );
    for (const key of ['systolic', 'diastolic', 'pulse', 'glucose']) {
      const f = byField.get(key);
      expect(f, `missing summary field ${key}`).toBeDefined();
      expect(f!.count).toBeGreaterThan(0);
      expect(f!.min).toBeLessThanOrEqual(f!.avg);
      expect(f!.avg).toBeLessThanOrEqual(f!.max);
    }

    for (const field of ['systolic', 'diastolic', 'pulse', 'glucose']) {
      const start = performance.now();
      const series = await request(app)
        .get(seriesUrl(P1, `?field=${field}&days=90`))
        .set('Authorization', token);
      const elapsed = performance.now() - start;

      expect(series.status).toBe(200);
      expect(elapsed).toBeLessThan(2000);
      expect(series.body.points.length).toBeGreaterThan(0);
    }
  });

  it('aggregates deterministic readings on a fresh patient exactly', async () => {
    const email = `t88-${Date.now()}@ehealth.test`;
    const phone = `+85510${Date.now() % 1_000_000_00}`.slice(0, 12);
    const reg = await request(app).post('/api/v1/auth/register').send({
      nameEn: 'T88 Patient',
      email,
      phone,
      password: 'Passw0rd!23',
    });
    expect(reg.status).toBe(201);
    const patientId: string = reg.body.user.id;
    const token = `Bearer ${reg.body.token}`;

    const DAY_MS = 24 * 60 * 60 * 1000;
    const expected: Record<string, { values: number[]; min: number; max: number; avg: number }> = {
      systolic: { values: [120, 140, 150], min: 120, max: 150, avg: 136.7 },
      diastolic: { values: [80, 90, 85], min: 80, max: 90, avg: 85 },
      pulse: { values: [70, 75, 80], min: 70, max: 80, avg: 75 },
      glucose: { values: [95, 110, 140], min: 95, max: 140, avg: 115 },
    };

    // 3 distinct days inside the last 7 days, at Phnom Penh midday so they
    // always fall on distinct, in-window calendar days regardless of the
    // runner's timezone or the current UTC hour.
    for (const daysAgo of [6, 5, 4]) {
      const measuredAt = new Date(Date.now() - daysAgo * DAY_MS).toISOString();
      const values = Object.fromEntries(
        Object.entries(expected).map(([field, spec]) => [field, spec.values[6 - daysAgo]]),
      );
      const res = await request(app)
        .post(readingsUrl(patientId))
        .set('Authorization', token)
        .send({ measuredAt, values });
      expect(res.status).toBe(201);
    }

    const summary = await request(app)
      .get(url(patientId, '?days=7'))
      .set('Authorization', token);
    expect(summary.status).toBe(200);

    const fields = summary.body.fields as Array<{
      fieldKey: string;
      min: number;
      max: number;
      avg: number;
      count: number;
    }>;
    for (const [key, spec] of Object.entries(expected)) {
      const f = fields.find((x) => x.fieldKey === key);
      expect(f, `missing field ${key}`).toBeDefined();
      expect(f!.count).toBe(3);
      expect(f!.min).toBe(spec.min);
      expect(f!.max).toBe(spec.max);
      expect(Math.abs(f!.avg - spec.avg)).toBeLessThanOrEqual(0.2);
    }
    expect(summary.body.outOfRangeCount).toBeGreaterThan(0);

    const series = await request(app)
      .get(seriesUrl(patientId, '?field=systolic&days=7'))
      .set('Authorization', token);
    expect(series.status).toBe(200);
    expect(series.body.points).toHaveLength(3);
    expect(series.body.points.map((p: { value: number }) => p.value)).toEqual([120, 140, 150]);
    const times = series.body.points.map((p: { measuredAt: string }) => p.measuredAt);
    expect([...times].sort()).toEqual(times);
  });
});

describe('T89 (#89): cross-module flow (Accounts + Readings + Reports)', () => {
  it('grants and revokes report access through the sharing link lifecycle', async () => {
    const stamp = Date.now();
    const patientEmail = `t89-pat-${stamp}@ehealth.test`;
    const patientPhone = `+85510${(stamp % 100_000_00).toString().padStart(8, '0')}`;
    const viewerEmail = `t89-view-${stamp}@ehealth.test`;
    const viewerPhone = `+85511${(stamp % 100_000_00).toString().padStart(8, '0')}`;

    const patReg = await request(app).post('/api/v1/auth/register').send({
      nameEn: 'T89 Patient',
      email: patientEmail,
      phone: patientPhone,
      password: 'Passw0rd!23',
    });
    expect(patReg.status).toBe(201);
    const patientId: string = patReg.body.user.id;
    const patientToken = `Bearer ${patReg.body.token}`;

    const viewReg = await request(app).post('/api/v1/auth/register').send({
      nameEn: 'T89 Viewer',
      email: viewerEmail,
      phone: viewerPhone,
      password: 'Passw0rd!23',
    });
    expect(viewReg.status).toBe(201);
    const viewerToken = `Bearer ${viewReg.body.token}`;

    const post = await request(app)
      .post(readingsUrl(patientId))
      .set('Authorization', patientToken)
      .send({ values: { systolic: 121, diastolic: 81, pulse: 71, glucose: 101 } });
    expect(post.status).toBe(201);

    // Before linking: the Viewer has no access at all.
    for (const path of [readingsUrl(patientId), url(patientId), seriesUrl(patientId, '?field=systolic')]) {
      const res = await request(app).get(path).set('Authorization', viewerToken);
      expect(res.status, path).toBe(403);
    }

    const code = await request(app)
      .post('/api/v1/sharing/codes')
      .set('Authorization', patientToken);
    expect(code.status).toBe(201);
    expect(code.body.code).toMatch(/^\d{6}$/);

    const request1 = await request(app)
      .post('/api/v1/sharing/requests')
      .set('Authorization', viewerToken)
      .send({ code: code.body.code });
    expect(request1.status).toBe(201);
    expect(request1.body.status).toBe('pending');
    const linkId: string = request1.body.id;

    // While pending: still no data access.
    for (const path of [readingsUrl(patientId), url(patientId)]) {
      const res = await request(app).get(path).set('Authorization', viewerToken);
      expect(res.status, path).toBe(403);
    }

    const approve = await request(app)
      .post(`/api/v1/sharing/links/${linkId}/approve`)
      .set('Authorization', patientToken)
      .send({ permission: 'read' });
    expect(approve.status).toBe(200);
    expect(approve.body).toMatchObject({ status: 'active', permission: 'read' });

    // After approval: read-only access to readings and reports.
    const readings = await request(app).get(readingsUrl(patientId)).set('Authorization', viewerToken);
    expect(readings.status).toBe(200);
    expect(readings.body.readings).toHaveLength(1);
    expect(readings.body.readings[0].values).toMatchObject({
      systolic: 121,
      diastolic: 81,
      pulse: 71,
      glucose: 101,
    });

    const summary = await request(app).get(url(patientId)).set('Authorization', viewerToken);
    expect(summary.status).toBe(200);
    expect(summary.body.patientId).toBe(patientId);

    const series = await request(app)
      .get(seriesUrl(patientId, '?field=systolic'))
      .set('Authorization', viewerToken);
    expect(series.status).toBe(200);
    expect(series.body.points).toHaveLength(1);
    expect(series.body.points[0].value).toBe(121);

    const write = await request(app)
      .post(readingsUrl(patientId))
      .set('Authorization', viewerToken)
      .send({ values: { systolic: 125, diastolic: 85 } });
    expect(write.status).toBe(403);

    // The Patient revokes the link.
    const revoke = await request(app)
      .delete(`/api/v1/sharing/links/${linkId}`)
      .set('Authorization', patientToken);
    expect(revoke.status).toBe(204);

    // Immediately after revocation: all Viewer access is gone again.
    for (const path of [readingsUrl(patientId), url(patientId), seriesUrl(patientId, '?field=systolic')]) {
      const res = await request(app).get(path).set('Authorization', viewerToken);
      expect(res.status, path).toBe(403);
    }
  });
});
