import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createApp } from '../../app';
import { signToken } from '../../shared/auth';
import { createDb, type Db, runMigrations } from '../../shared/db';
import { runSeeds, runStartups } from '../index';
import { createAdmin } from './create-admin';

let db: Db;
let app: ReturnType<typeof createApp>;

beforeAll(async () => {
  db = createDb(':memory:');
  await runMigrations(db);
  await runStartups(db);
  await runSeeds(db);
  app = createApp(() => db);
});

afterAll(async () => {
  await db.$close();
});

const bearer = async (id: string, role: 'user' | 'admin' = 'user') =>
  `Bearer ${await signToken({ id, role, name: id })}`;
const admin = () => bearer('a1', 'admin');
const login = (identifier: string, password: string) =>
  request(app).post('/api/v1/auth/login').send({ identifier, password });
const suspend = async (id: string, suspended: boolean) =>
  request(app)
    .patch(`/api/v1/admin/users/${id}`)
    .set('Authorization', await admin())
    .send({ suspended });
const linksOf = async (id: string) =>
  request(app)
    .get(`/api/v1/admin/users/${id}/links`)
    .set('Authorization', await admin());

describe('admin routes', () => {
  it('are closed to anyone who is not an admin', async () => {
    const user = await bearer('p1');
    for (const call of [
      request(app).get('/api/v1/admin/users'),
      request(app).patch('/api/v1/admin/users/p2').send({ suspended: true }),
      request(app).get('/api/v1/admin/users/p1/links'),
      request(app).delete('/api/v1/admin/users/p1/links/link-d1-p1'),
    ]) {
      expect((await call.set('Authorization', user)).status).toBe(403);
    }
    expect((await request(app).get('/api/v1/admin/users')).status).toBe(401);
  });

  it('searches accounts and never returns password hashes or connections', async () => {
    const res = await request(app)
      .get('/api/v1/admin/users?q=chantha')
      .set('Authorization', await admin());
    expect(res.status).toBe(200);
    expect(res.body.users.map((u: { id: string }) => u.id)).toEqual(['p1']);
    expect(res.body.users[0]).not.toHaveProperty('passwordHash');
    expect(res.body.users[0]).not.toHaveProperty('sharesWith');

    const wildcard = await request(app)
      .get('/api/v1/admin/users?q=%25')
      .set('Authorization', await admin());
    expect(wildcard.body.users).toEqual([]);
  });

  it('suspends an account: sign-in and the old token stop working until it is restored', async () => {
    const before = await login('012 345 678', '123456');
    const token = `Bearer ${before.body.token}`;
    const me = () => request(app).get('/api/v1/auth/me').set('Authorization', token);

    const res = await suspend('p1', true);
    expect(res.status).toBe(200);
    expect(res.body.suspendedAt).toEqual(expect.any(String));

    const locked = await me();
    expect(locked.status).toBe(401);
    expect(locked.body.error.code).toBe('account_suspended');
    const signIn = await login('012 345 678', '123456');
    expect(signIn.status).toBe(403);
    expect(signIn.body.error.code).toBe('account_suspended');
    // a wrong password does not reveal the suspension
    expect((await login('012 345 678', 'wrong-pass')).status).toBe(401);

    expect((await suspend('p1', false)).body.suspendedAt).toBeNull();
    expect((await me()).status).toBe(200);
    expect((await login('012 345 678', '123456')).status).toBe(200);
  });

  it('cannot suspend an admin, and 404s for an unknown account', async () => {
    const self = await suspend('a1', true);
    expect(self.status).toBe(403);
    expect(self.body.error.code).toBe('cannot_suspend_admin');
    expect((await suspend('nobody', true)).status).toBe(404);
  });

  it('shows one account both ways: who sees their data, and whose data they see', async () => {
    const owner = await linksOf('p1');
    const sharedWith = owner.body.sharesWith.map((l: { person: { id: string } }) => l.person.id);
    expect(sharedWith).toEqual(expect.arrayContaining(['d1', 'f1', 'd2']));
    expect(owner.body.hasAccessTo).toEqual([]);

    const viewer = await linksOf('c1');
    const sees = viewer.body.hasAccessTo.map((l: { person: { id: string } }) => l.person.id);
    expect(sees.sort()).toEqual(['p2', 'p4']);
    expect(viewer.body.sharesWith).toEqual([]);
  });

  it('cuts a connection, which removes the access at once', async () => {
    const summary = async () =>
      request(app)
        .get('/api/v1/patients/p2/summary')
        .set('Authorization', await bearer('c1'));
    const cut = async (userId: string) =>
      request(app)
        .delete(`/api/v1/admin/users/${userId}/links/link-c1-p2`)
        .set('Authorization', await admin());

    expect((await summary()).status).toBe(200);
    // not this account's link
    expect((await cut('p1')).status).toBe(404);
    expect((await cut('p2')).status).toBe(204);
    expect((await summary()).status).toBe(403);
    expect((await cut('p2')).status).toBe(404);
    const left = (await linksOf('c1')).body.hasAccessTo;
    expect(left.map((l: { id: string }) => l.id)).toEqual(['link-c1-p4']);
  });
});

describe('createAdmin', () => {
  it('makes an admin who can sign in, and refuses a short password or a used email', async () => {
    const values = { email: 'Boss@Example.com', name: 'Boss', password: 'a-long-password' };
    await createAdmin(db, values);
    const res = await login('boss@example.com', 'a-long-password');
    expect(res.status).toBe(200);
    expect(res.body.user.role).toBe('admin');

    await expect(createAdmin(db, values)).rejects.toThrow('already has an account');
    await expect(
      createAdmin(db, { ...values, email: 'two@example.com', password: 'short' }),
    ).rejects.toThrow();
  });
});
