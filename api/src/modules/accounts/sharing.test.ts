import { eq } from 'drizzle-orm';
import request from 'supertest';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { createApp } from '../../app';
import { signToken } from '../../shared/auth';
import { createDb, type Db, runMigrations } from '../../shared/db';
import { runSeeds, runStartups } from '../index';
import { resetRateLimits } from './rate-limit';
import { inviteCodes, users } from './schema';

let db: Db;
let app: ReturnType<typeof createApp>;

beforeAll(async () => {
  db = createDb(':memory:');
  await runMigrations(db);
  await runStartups(db);
  await runSeeds(db);
  app = createApp(() => db);
});

beforeEach(() => resetRateLimits());

afterAll(async () => {
  await db.$close();
});

const as = async (id: string) => `Bearer ${await signToken({ id, role: 'user', name: id })}`;
const newCode = async (owner: string) => {
  const res = await request(app)
    .post('/api/v1/sharing/codes')
    .set('Authorization', await as(owner));
  expect(res.status).toBe(201);
  return res.body.code as string;
};
const redeem = async (who: string, code: string) =>
  request(app)
    .post('/api/v1/sharing/requests')
    .set('Authorization', await as(who))
    .send({ code });
const approve = async (owner: string, linkId: string, body: object = {}) =>
  request(app)
    .post(`/api/v1/sharing/links/${linkId}/approve`)
    .set('Authorization', await as(owner))
    .send(body);
const change = async (owner: string, linkId: string, permission: string) =>
  request(app)
    .patch(`/api/v1/sharing/links/${linkId}`)
    .set('Authorization', await as(owner))
    .send({ permission });
const remove = async (who: string, linkId: string) =>
  request(app)
    .delete(`/api/v1/sharing/links/${linkId}`)
    .set('Authorization', await as(who));
const list = async (who: string) =>
  request(app)
    .get('/api/v1/sharing')
    .set('Authorization', await as(who));
const view = async (who: string, owner: string) =>
  (
    await request(app)
      .get(`/api/v1/patients/${owner}/summary`)
      .set('Authorization', await as(who))
  ).status;
const write = async (who: string, owner: string) =>
  (
    await request(app)
      .post(`/api/v1/patients/${owner}/readings`)
      .set('Authorization', await as(who))
      .send({ values: { pulse: 70 } })
  ).status;

describe('sharing', () => {
  it('gives no access until the owner approves, then read only by default', async () => {
    const code = await newCode('p5');
    expect(code).toMatch(/^\d{6}$/);

    const asked = await redeem('p6', code);
    expect(asked.status).toBe(201);
    expect(asked.body).toMatchObject({ status: 'pending', person: { id: 'p5' } });
    expect(asked.body.person.phone).toBeNull(); // no contact details before approval
    expect(await view('p6', 'p5')).toBe(403);

    const waiting = (await list('p5')).body.sharedByMe.find(
      (l: { person: { id: string } }) => l.person.id === 'p6',
    );
    expect(waiting.person.phone).toEqual(expect.any(String));

    // only the owner can approve
    expect((await approve('p6', asked.body.id)).status).toBe(404);
    const ok = await approve('p5', asked.body.id);
    expect(ok.status).toBe(200);
    expect(ok.body).toMatchObject({ status: 'active', permission: 'read' });
    expect(await view('p6', 'p5')).toBe(200);
    expect(await write('p6', 'p5')).toBe(403);
    // one direction only
    expect(await view('p5', 'p6')).toBe(403);
  });

  it('lets the owner change the permission, and either side remove the link', async () => {
    const asked = await redeem('p8', await newCode('p7'));
    await approve('p7', asked.body.id, { permission: 'write' });
    expect(await write('p8', 'p7')).toBe(201);

    expect((await change('p8', asked.body.id, 'write')).status).toBe(404);
    expect((await change('p7', asked.body.id, 'read')).body.permission).toBe('read');
    expect(await write('p8', 'p7')).toBe(403);

    expect((await remove('p1', asked.body.id)).status).toBe(404); // a stranger
    expect((await remove('p8', asked.body.id)).status).toBe(204); // leaving
    expect(await view('p8', 'p7')).toBe(403);
    expect((await approve('p7', asked.body.id)).status).toBe(404);

    // asking again starts over as a pending, read-only request
    const again = await redeem('p8', await newCode('p7'));
    expect(again.body).toMatchObject({ id: asked.body.id, status: 'pending', permission: 'read' });
  });

  it('accepts a code once, and only the newest unexpired one', async () => {
    const old = await newCode('p2');
    const code = await newCode('p2');
    if (old !== code) expect((await redeem('p3', old)).status).toBe(400);

    expect((await redeem('p3', code)).status).toBe(201);
    const reused = await redeem('p4', code);
    expect(reused.status).toBe(400);
    expect(reused.body.error.code).toBe('invalid_code');

    const expired = await newCode('p2');
    await db
      .update(inviteCodes)
      .set({ expiresAt: new Date(Date.now() - 1000).toISOString() })
      .where(eq(inviteCodes.code, expired));
    expect((await redeem('p4', expired)).status).toBe(400);
  });

  it('refuses your own code, someone already linked, and a suspended owner', async () => {
    const own = await newCode('p1');
    expect((await redeem('p1', own)).body.error.code).toBe('own_code');
    // d1 is already linked to p1; the code is not used up by that
    expect((await redeem('d1', own)).body.error.code).toBe('already_linked');
    expect((await redeem('p3', own)).status).toBe(201);

    const code = await newCode('p4');
    await db.update(users).set({ suspendedAt: new Date().toISOString() }).where(eq(users.id, 'p4'));
    expect((await redeem('p3', code)).status).toBe(400);
  });

  it('makes a 24 hour link token that works like a code, once', async () => {
    const make = async (body?: object) => {
      const req = request(app)
        .post('/api/v1/sharing/codes')
        .set('Authorization', await as('p6'));
      return body ? req.send(body) : req;
    };
    const code = await make(); // no body: a 10 minute code
    const link = await make({ kind: 'link' });
    expect(code.body.code).toMatch(/^\d{6}$/);
    expect(link.body.code).toMatch(/^[A-Za-z0-9_-]{32}$/);
    const lifetime = (iso: string) => Date.parse(iso) - Date.now();
    expect(lifetime(code.body.expiresAt)).toBeLessThanOrEqual(10 * 60_000);
    expect(lifetime(link.body.expiresAt)).toBeGreaterThan(23 * 60 * 60_000);
    expect((await make({ kind: 'forever' })).status).toBe(400);

    // making a link did not cancel the code, and a new code does not cancel the link
    expect((await redeem('p3', code.body.code)).status).toBe(201);
    await make();
    const asked = await redeem('p7', link.body.code);
    expect(asked.status).toBe(201);
    expect(asked.body.status).toBe('pending');
    expect((await redeem('p2', link.body.code)).status).toBe(400);
  });

  it('needs a token, rejects a malformed code and limits guessing', async () => {
    expect((await request(app).post('/api/v1/sharing/codes')).status).toBe(401);
    expect((await redeem('p3', '12ab')).status).toBe(400);
    let last = 0;
    for (let i = 0; i < 10; i++) last = (await redeem('p3', '000000')).status;
    expect(last).toBe(429);
  });
});
