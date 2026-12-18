import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest';
import { createApp } from '../../app';
import { signToken } from '../../shared/auth';
import { createDb, type Db, runMigrations } from '../../shared/db';
import { runSeeds, runStartups } from '../index';

// The demo database is what a show runs on. These tests keep its story from drifting:
// every patient has data, and the doctor's list has a few people worth looking at.
const NOW = new Date('2026-12-20T05:00:00Z'); // 12:00 in Phnom Penh

let db: Db;
let app: ReturnType<typeof createApp>;

type Row = {
  person: { id: string };
  isMe: boolean;
  permission: string;
  latest: unknown;
  recordedToday: boolean;
  needsAttention: boolean;
};

const overviewOf = async (id: string, role: 'user' | 'doctor' = 'user') => {
  const token = await signToken({ id, role, name: id });
  const res = await request(app).get('/api/v1/overview').set('Authorization', `Bearer ${token}`);
  expect(res.status).toBe(200);
  return res.body.people as Row[];
};

beforeAll(async () => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  db = createDb(':memory:');
  await runMigrations(db);
  await runStartups(db);
  await runSeeds(db);
  app = createApp(() => db);
});

afterAll(async () => {
  vi.useRealTimers();
  await db.$close();
});

describe('demo data', () => {
  it("gives the doctor 8 patients, all with readings, and Dr. Lim's own too", async () => {
    const people = await overviewOf('d1', 'doctor');
    expect(people).toHaveLength(9);
    expect(people.filter((p) => !p.latest)).toEqual([]);
    expect(people.find((p) => p.isMe)).toMatchObject({ person: { id: 'd1' }, permission: 'self' });
  });

  it('flags only a few patients, so the list tells people apart', async () => {
    const people = await overviewOf('d1', 'doctor');
    const flagged = people
      .filter((p) => p.needsAttention)
      .map((p) => p.person.id)
      .sort();
    // p4 blood pressure, p6 glucose, p3 glucose and missed days, p7 stopped recording
    expect(flagged).toEqual(['p3', 'p4', 'p6', 'p7']);
    expect(people.slice(0, 4).every((p) => p.needsAttention)).toBe(true); // and they come first
    for (const calm of ['p1', 'p2', 'p5', 'p8', 'd1']) {
      expect(people.find((p) => p.person.id === calm)?.needsAttention).toBe(false);
    }
  });

  it('shows who recorded today, and who did not', async () => {
    const people = await overviewOf('d1', 'doctor');
    const today = (id: string) => people.find((p) => p.person.id === id)?.recordedToday;
    expect(today('p2')).toBe(true);
    expect(today('p1')).toBe(false); // skips today on purpose
    expect(today('p7')).toBe(false); // stopped recording
  });

  it('gives a family member their own readings plus two people to switch between', async () => {
    const people = await overviewOf('f1');
    expect(people.map((p) => p.person.id).sort()).toEqual(['f1', 'p1', 'p2']);
    expect(people.find((p) => p.isMe)?.latest).not.toBeNull();
  });

  it('gives a caretaker who records nothing themselves the people they look after, with add permission', async () => {
    const people = await overviewOf('c1');
    expect(people.find((p) => p.isMe)?.latest).toBeNull();
    const others = people.filter((p) => !p.isMe);
    expect(others.map((p) => p.person.id).sort()).toEqual(['p2', 'p4']);
    expect(others.every((p) => p.permission === 'write')).toBe(true);
  });

  it('gives a patient who shares with others just their own data', async () => {
    const people = await overviewOf('p1');
    expect(people.map((p) => p.person.id)).toEqual(['p1']);
  });
});
