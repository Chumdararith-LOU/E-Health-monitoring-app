import { eq } from 'drizzle-orm';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createApp } from '../../app';
import { runSeeds, runStartups } from '../../modules';
import { patientLinks } from '../../modules/accounts';
import { signToken } from '../auth';
import { closeDb, createDb, type Db, runMigrations } from '../db';
import { devUsers } from '../dev/dev-users';

let db: Db;
let app: ReturnType<typeof createApp>;

const patientId = devUsers.patient.id;
const as = async (role: keyof typeof devUsers) => `Bearer ${await signToken(devUsers[role])}`;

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

describe('Offline Sync API (/sync/push & /sync/pull)', () => {
  it('pushes offline reading with client UUID idempotently and supports soft delete', async () => {
    const offlineId = 'offline-r-001';
    const now = new Date().toISOString();

    const pushPayload = {
      readings: [
        {
          id: offlineId,
          patientId,
          measuredAt: now,
          method: 'manual',
          note: 'Recorded offline',
          values: { systolic: 120, diastolic: 80, pulse: 72, glucose: 98 },
          createdAt: now,
          updatedAt: now,
          deletedAt: null,
        },
      ],
      reminders: [
        {
          patientId,
          enabled: true,
          minutesAfterMidnight: 405,
          updatedAt: now,
        },
      ],
    };

    // First push
    const res1 = await request(app)
      .post('/api/v1/sync/push')
      .set('Authorization', await as('patient'))
      .send(pushPayload);
    expect(res1.status).toBe(200);
    expect(res1.body.acceptedReadingIds).toEqual([offlineId]);
    expect(res1.body.rejectedReadings).toEqual([]);
    expect(res1.body.acceptedReminderPatientIds).toEqual([patientId]);

    // Duplicate retry with the same UUID must succeed without creating duplicates
    const res2 = await request(app)
      .post('/api/v1/sync/push')
      .set('Authorization', await as('patient'))
      .send(pushPayload);
    expect(res2.status).toBe(200);
    expect(res2.body.acceptedReadingIds).toEqual([offlineId]);

    const listRes = await request(app)
      .get(`/api/v1/patients/${patientId}/readings?limit=100`)
      .set('Authorization', await as('patient'));
    expect(listRes.status).toBe(200);
    expect(listRes.body.readings.filter((r: { id: string }) => r.id === offlineId)).toHaveLength(1);

    // Soft-delete offline and push
    const deleteTime = new Date(Date.now() + 1000).toISOString();
    const delPush = await request(app)
      .post('/api/v1/sync/push')
      .set('Authorization', await as('patient'))
      .send({
        readings: [
          {
            ...pushPayload.readings[0],
            updatedAt: deleteTime,
            deletedAt: deleteTime,
          },
        ],
      });
    expect(delPush.status).toBe(200);
    expect(delPush.body.acceptedReadingIds).toEqual([offlineId]);

    // Hidden from normal GET /readings, but visible as deletedAt tombstone in /sync/pull
    const listAfterDel = await request(app)
      .get(`/api/v1/patients/${patientId}/readings?limit=100`)
      .set('Authorization', await as('patient'));
    expect(listAfterDel.body.readings.some((r: { id: string }) => r.id === offlineId)).toBe(false);

    const pullRes = await request(app)
      .get('/api/v1/sync/pull')
      .set('Authorization', await as('patient'));
    expect(pullRes.status).toBe(200);
    const pulled = (pullRes.body.readings as Array<{ id: string; deletedAt: string | null }>).find(
      (r) => r.id === offlineId,
    );
    expect(pulled).toBeDefined();
    expect(pulled!.deletedAt).toBe(deleteTime);
  });

  it('rejects family write pushes and reports revokedPatientIds on pull', async () => {
    const now = new Date().toISOString();
    const pushRes = await request(app)
      .post('/api/v1/sync/push')
      .set('Authorization', await as('family'))
      .send({
        readings: [
          {
            id: 'offline-family-nope',
            patientId,
            measuredAt: now,
            method: 'manual',
            values: { systolic: 120, diastolic: 80 },
            updatedAt: now,
          },
        ],
      });
    expect(pushRes.status).toBe(200);
    expect(pushRes.body.acceptedReadingIds).toEqual([]);
    expect(pushRes.body.rejectedReadings).toEqual([
      { id: 'offline-family-nope', code: 'forbidden', messageKey: 'errors.forbidden' },
    ]);

    // Revoke link-dev-family-patient and verify pull reports revokedPatientIds and leaks 0 readings for that patient
    await db
      .update(patientLinks)
      .set({ status: 'revoked', updatedAt: new Date().toISOString() })
      .where(eq(patientLinks.id, 'link-dev-family-patient'));

    const pullRes = await request(app)
      .get('/api/v1/sync/pull')
      .set('Authorization', await as('family'));
    expect(pullRes.status).toBe(200);
    expect(pullRes.body.revokedPatientIds).toContain(patientId);
    expect(
      (pullRes.body.readings as Array<{ patientId: string }>).some((r) => r.patientId === patientId),
    ).toBe(false);
  });
});
