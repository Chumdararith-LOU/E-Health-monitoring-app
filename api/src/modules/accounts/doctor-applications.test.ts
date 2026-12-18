import express from 'express';
import request from 'supertest';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { createApp, errorHandler } from '../../app';
import { requireAuth, requireRole, signToken } from '../../shared/auth';
import { createDb, type Db, runMigrations } from '../../shared/db';
import { runSeeds, runStartups } from '../index';
import { detectDocumentType, MAX_DOCUMENT_BYTES } from './doctor-applications';
import { type DocumentStore, setDocumentStore } from './documents';
import { resetRateLimits } from './rate-limit';

let db: Db;
let app: ReturnType<typeof createApp>;
const files = new Map<string, Buffer>();

// the folder or bucket is replaced by a Map, so the tests see exactly what was kept
const memoryStore: DocumentStore = {
  put: async (key, bytes) => void files.set(key, bytes),
  get: async (key) => files.get(key) ?? null,
  delete: async (key) => void files.delete(key),
};

const jpeg = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.from('licence photo')]);
const png = Buffer.concat([
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
  Buffer.from('licence scan'),
]);
const pdf = Buffer.from('%PDF-1.7 licence');

beforeAll(async () => {
  db = createDb(':memory:');
  await runMigrations(db);
  await runStartups(db);
  await runSeeds(db);
  app = createApp(() => db);
  setDocumentStore(memoryStore);
});

beforeEach(() => resetRateLimits());

afterAll(async () => {
  setDocumentStore(undefined);
  await db.$close();
});

const bearer = async (id: string, role: 'user' | 'doctor' | 'admin' = 'user') =>
  `Bearer ${await signToken({ id, role, name: id })}`;

const submit = async (
  who: string,
  body: Buffer | string,
  type = 'image/jpeg',
  licenseNo = 'KH-12345',
) =>
  request(app)
    .post(`/api/v1/doctor-applications${licenseNo ? `?licenseNo=${licenseNo}` : ''}`)
    .set('Authorization', await bearer(who))
    .set('Content-Type', type)
    .send(body);

const listPending = async () =>
  (
    await request(app)
      .get('/api/v1/admin/doctor-applications')
      .set('Authorization', await bearer('a1', 'admin'))
  ).body.applications as { id: string; applicant: { id: string } }[];
const decide = async (id: string, action: 'approve' | 'reject', body: object = {}) =>
  request(app)
    .post(`/api/v1/admin/doctor-applications/${id}/${action}`)
    .set('Authorization', await bearer('a1', 'admin'))
    .send(body);
const mine = async (who: string) =>
  (
    await request(app)
      .get('/api/v1/doctor-applications/mine')
      .set('Authorization', await bearer(who))
  ).body.application;

describe('the type of a file', () => {
  it('comes from its first bytes, not from what the request claims', () => {
    expect(detectDocumentType(jpeg)).toBe('image/jpeg');
    expect(detectDocumentType(png)).toBe('image/png');
    expect(detectDocumentType(pdf)).toBe('application/pdf');
    expect(detectDocumentType(Buffer.from('<script>alert(1)</script>'))).toBeNull();
    expect(detectDocumentType(Buffer.alloc(0))).toBeNull();
  });
});

describe('sending an application', () => {
  it('keeps the file in the store and only a pending record in the database', async () => {
    const res = await submit('p1', jpeg);
    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({
      status: 'pending',
      licenseNo: 'KH-12345',
      rejectReason: null,
    });
    expect(res.body).not.toHaveProperty('documentKey');
    expect(files.get(res.body.id)).toEqual(jpeg);
    expect((await mine('p1')).id).toBe(res.body.id);
  });

  it('accepts png and pdf too', async () => {
    expect((await submit('p2', png, 'image/png')).status).toBe(201);
    expect((await submit('p3', pdf, 'application/pdf')).status).toBe(201);
  });

  it('refuses a file whose real type is not allowed, or differs from what it claims', async () => {
    const html = await submit('p4', Buffer.from('<html></html>'), 'image/jpeg');
    expect(html.status).toBe(400);
    expect(html.body.error.code).toBe('unsupported_document');
    expect((await submit('p4', jpeg, 'image/png')).status).toBe(400); // a jpeg claiming to be a png
    expect((await submit('p4', 'just text', 'text/plain')).status).toBe(400);
    expect((await submit('p4', Buffer.alloc(0), 'image/png')).status).toBe(400);
    expect(await mine('p4')).toBeNull();
  });

  it('refuses a file over 5 MB and a missing or tiny licence number', async () => {
    const big = Buffer.concat([jpeg, Buffer.alloc(MAX_DOCUMENT_BYTES)]);
    expect((await submit('p4', big)).status).toBe(413);
    expect((await submit('p4', jpeg, 'image/jpeg', '')).status).toBe(400);
    expect((await submit('p4', jpeg, 'image/jpeg', 'ab')).status).toBe(400);
  });

  it('allows one open application per person, and needs a signed-in user', async () => {
    const before = files.size;
    const again = await submit('p1', jpeg);
    expect(again.status).toBe(409);
    expect(again.body.error.code).toBe('application_pending');
    expect(files.size).toBe(before); // the refused file was not kept
    expect(
      (await request(app).post('/api/v1/doctor-applications?licenseNo=KH-1').send(jpeg)).status,
    ).toBe(401);
  });

  it('is not for doctors or admins', async () => {
    const doctor = await request(app)
      .post('/api/v1/doctor-applications?licenseNo=KH-9999')
      .set('Authorization', await bearer('d1', 'user')) // the token role is ignored: d1 is a doctor
      .set('Content-Type', 'image/jpeg')
      .send(jpeg);
    expect(doctor.status).toBe(409);
    expect(doctor.body.error.code).toBe('already_doctor');
    const admin = await request(app)
      .post('/api/v1/doctor-applications?licenseNo=KH-9999')
      .set('Authorization', await bearer('a1', 'admin'))
      .set('Content-Type', 'image/jpeg')
      .send(jpeg);
    expect(admin.status).toBe(403);
  });
});

describe('reviewing applications', () => {
  it('is closed to everyone but admins', async () => {
    const id = (await listPending())[0].id;
    for (const call of [
      request(app).get('/api/v1/admin/doctor-applications'),
      request(app).get(`/api/v1/admin/doctor-applications/${id}/document`),
      request(app).post(`/api/v1/admin/doctor-applications/${id}/approve`),
      request(app).post(`/api/v1/admin/doctor-applications/${id}/reject`).send({ reason: 'x' }),
    ]) {
      expect((await call.set('Authorization', await bearer('p1'))).status).toBe(403);
    }
    expect((await request(app).get('/api/v1/admin/doctor-applications')).status).toBe(401);
  });

  it('lists who applied, and serves the document only with no caching or sniffing', async () => {
    const pending = await listPending();
    expect(pending.map((a) => a.applicant.id)).toEqual(expect.arrayContaining(['p1', 'p2', 'p3']));
    const mineP1 = pending.find((a) => a.applicant.id === 'p1')!;

    const doc = await request(app)
      .get(`/api/v1/admin/doctor-applications/${mineP1.id}/document`)
      .set('Authorization', await bearer('a1', 'admin'))
      .buffer(true)
      .parse((res, done) => {
        const chunks: Buffer[] = [];
        res.on('data', (c: Buffer) => chunks.push(c));
        res.on('end', () => done(null, Buffer.concat(chunks)));
      });
    expect(doc.status).toBe(200);
    expect(doc.headers['content-type']).toBe('image/jpeg');
    expect(doc.headers['cache-control']).toBe('no-store');
    expect(doc.headers['x-content-type-options']).toBe('nosniff');
    expect(doc.body).toEqual(jpeg);

    expect(
      (
        await request(app)
          .get('/api/v1/admin/doctor-applications/nope/document')
          .set('Authorization', await bearer('a1', 'admin'))
      ).status,
    ).toBe(404);
  });

  it('rejects with a reason, which the applicant sees, and they may apply again', async () => {
    const id = (await listPending()).find((a) => a.applicant.id === 'p3')!.id;
    expect((await decide(id, 'reject', {})).status).toBe(400); // a reason is needed
    expect((await decide(id, 'reject', { reason: 'The photo is blurry.' })).status).toBe(204);

    expect(await mine('p3')).toMatchObject({
      status: 'rejected',
      rejectReason: 'The photo is blurry.',
    });
    expect((await decide(id, 'approve')).status).toBe(409); // already decided
    expect((await submit('p3', pdf, 'application/pdf', 'KH-54321')).status).toBe(201);
    expect((await mine('p3')).licenseNo).toBe('KH-54321');
  });

  it('approves: the person becomes a doctor, and their old token notices at once', async () => {
    // a small route only doctors may use, behind the same login check as the real API
    const doctorOnly = express()
      .get(
        '/doctor-only',
        requireAuth,
        requireRole('doctor'),
        (_req, res) => void res.json({ ok: true }),
      )
      .use(errorHandler);
    const oldToken = await bearer('p1', 'user'); // signed before they were a doctor
    const check = async () =>
      (await request(doctorOnly).get('/doctor-only').set('Authorization', oldToken)).status;
    expect(await check()).toBe(403);

    const id = (await listPending()).find((a) => a.applicant.id === 'p1')!.id;
    expect((await decide(id, 'approve')).status).toBe(204);
    expect(await check()).toBe(200); // no new sign-in needed
    expect((await mine('p1')).status).toBe('approved');
    expect((await decide('missing', 'approve')).status).toBe(404);

    // and an admin can take it away again
    const revoke = await request(app)
      .patch('/api/v1/admin/users/p1')
      .set('Authorization', await bearer('a1', 'admin'))
      .send({ role: 'user' });
    expect(revoke.status).toBe(200);
    expect(revoke.body.role).toBe('user');
    expect(await check()).toBe(403);
  });

  it('cannot make an admin into a user, or set any other role', async () => {
    const admin = await bearer('a1', 'admin');
    const onAdmin = await request(app)
      .patch('/api/v1/admin/users/a1')
      .set('Authorization', admin)
      .send({ role: 'user' });
    expect(onAdmin.status).toBe(403);
    for (const role of ['admin', 'doctor']) {
      const res = await request(app)
        .patch('/api/v1/admin/users/p2')
        .set('Authorization', admin)
        .send({ role });
      expect(res.status).toBe(400);
    }
    expect(
      (await request(app).patch('/api/v1/admin/users/p2').set('Authorization', admin).send({}))
        .status,
    ).toBe(400);
  });
});
