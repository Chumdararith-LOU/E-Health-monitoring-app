import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createDb, type Db, runMigrations } from '../../shared/db';
import { runSeeds, runStartups } from '../index';
import { canViewPatient, canWritePatient } from './access';
import { patientLinks } from './schema';

let db: Db;

beforeAll(async () => {
  db = createDb(':memory:');
  await runMigrations(db);
  await runStartups(db);
  await runSeeds(db);
});

afterAll(async () => {
  await db.$close();
});

const as = (id: string, role: 'user' | 'admin' = 'user') => ({ id, role, name: id });

describe("access to a person's data", () => {
  it('lets the owner and an admin view and write', async () => {
    for (const user of [as('p1'), as('a1', 'admin')]) {
      expect(await canViewPatient(db, user, 'p1')).toBe(true);
      expect(await canWritePatient(db, user, 'p1')).toBe(true);
    }
  });

  it('read lets view only, write lets view and write', async () => {
    // seeded: d1 reads p1, c1 writes for p2
    expect(await canViewPatient(db, as('d1'), 'p1')).toBe(true);
    expect(await canWritePatient(db, as('d1'), 'p1')).toBe(false);
    expect(await canViewPatient(db, as('c1'), 'p2')).toBe(true);
    expect(await canWritePatient(db, as('c1'), 'p2')).toBe(true);
  });

  it('gives nothing without an active link', async () => {
    // no link at all, and d2's link to p1 is still pending
    for (const [viewer, owner] of [
      ['p2', 'p1'],
      ['d2', 'p1'],
    ] as const) {
      expect(await canViewPatient(db, as(viewer), owner)).toBe(false);
      expect(await canWritePatient(db, as(viewer), owner)).toBe(false);
    }
  });

  it('works in one direction only', async () => {
    await db
      .insert(patientLinks)
      .values({ patientId: 'p3', userId: 'p4', status: 'active', permission: 'write' });
    expect(await canWritePatient(db, as('p4'), 'p3')).toBe(true);
    expect(await canViewPatient(db, as('p3'), 'p4')).toBe(false);
  });
});
