import request from 'supertest';
import { afterAll, afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { createApp } from '../../app';
import { signToken } from '../../shared/auth';
import { createDb, type Db, runMigrations } from '../../shared/db';
import { newId } from '../../shared/ids';
import { runStartups } from '../index';
import { readings, readingValues } from '../readings';
import { patientLinks, users } from './schema';

const DAY = 24 * 60 * 60 * 1000;
// 12:00 in Phnom Penh, so "today" and "yesterday" are clear
const NOW = new Date('2026-12-20T05:00:00Z');
const ME = 'ov-me';

let db: Db;
let app: ReturnType<typeof createApp>;
let token: string;

async function addUser(id: string, name = id) {
  await db
    .insert(users)
    .values({ id, role: 'user', nameEn: name, nameKm: name, passwordHash: 'x' });
}

/** Someone who shares with me (or, with `status`, only asked). */
async function addPerson(
  id: string,
  options: {
    permission?: 'read' | 'write';
    status?: 'active' | 'pending' | 'revoked';
    name?: string;
  } = {},
) {
  await addUser(id, options.name);
  await db.insert(patientLinks).values({
    patientId: id,
    userId: ME,
    permission: options.permission ?? 'read',
    status: options.status ?? 'active',
  });
}

async function addReading(
  patientId: string,
  daysAgo: number,
  values: Record<string, number>,
  deleted = false,
) {
  const id = newId();
  const measuredAt = new Date(NOW.getTime() - daysAgo * DAY).toISOString();
  await db.insert(readings).values({
    id,
    patientId,
    enteredBy: patientId,
    measuredAt,
    deletedAt: deleted ? measuredAt : null,
  });
  await db
    .insert(readingValues)
    .values(
      Object.entries(values).map(([fieldKey, value]) => ({ readingId: id, fieldKey, value })),
    );
}

async function overview() {
  const res = await request(app).get('/api/v1/overview').set('Authorization', `Bearer ${token}`);
  expect(res.status).toBe(200);
  return res.body.people as {
    person: { id: string };
    isMe: boolean;
    permission: string;
    latest: { measuredAt: string; values: Record<string, number> } | null;
    recordedToday: boolean;
    avg7: Record<string, number>;
    outOfRange7: number;
    missedDays7: number;
    needsAttention: boolean;
  }[];
}
const row = async (id: string) => (await overview()).find((p) => p.person.id === id)!;

beforeAll(async () => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  db = createDb(':memory:');
  await runMigrations(db);
  await runStartups(db); // the normal ranges: systolic 90-129, diastolic 60-84, pulse 60-100, glucose 70-130
  app = createApp(() => db);
  await addUser(ME, 'Me');
  token = await signToken({ id: ME, role: 'user', name: 'Me' });
});

afterEach(() => vi.setSystemTime(NOW));

afterAll(async () => {
  vi.useRealTimers();
  await db.$close();
});

describe('GET /overview', () => {
  it('needs a sign-in', async () => {
    expect((await request(app).get('/api/v1/overview')).status).toBe(401);
  });

  it('lists me and only the people who share with me, with what I may do', async () => {
    await addPerson('ov-reads', { permission: 'read' });
    await addPerson('ov-writes', { permission: 'write' });
    await addPerson('ov-pending', { status: 'pending' });
    await addPerson('ov-revoked', { status: 'revoked' });
    await addUser('ov-stranger'); // no link at all
    await db
      .insert(patientLinks)
      .values({ patientId: ME, userId: 'ov-stranger', status: 'active' }); // the other way round

    const people = await overview();
    const byId = Object.fromEntries(people.map((p) => [p.person.id, p]));
    expect(Object.keys(byId).sort()).toEqual([ME, 'ov-reads', 'ov-writes'].sort());
    expect(byId[ME]).toMatchObject({ isMe: true, permission: 'self' });
    expect(byId['ov-reads']).toMatchObject({ isMe: false, permission: 'read' });
    expect(byId['ov-writes']).toMatchObject({ isMe: false, permission: 'write' });
  });

  it('shows a person with no readings as empty, without raising an alarm', async () => {
    await addPerson('ov-empty');
    expect(await row('ov-empty')).toMatchObject({
      latest: null,
      recordedToday: false,
      avg7: {},
      outOfRange7: 0,
      missedDays7: 0,
      needsAttention: false,
    });
  });

  it('gives the newest reading, whether today is recorded, and a 7-day average that ignores older days', async () => {
    await addPerson('ov-avg');
    await addReading('ov-avg', 0, { systolic: 120, diastolic: 80 });
    await addReading('ov-avg', 3, { systolic: 128, diastolic: 82 });
    await addReading('ov-avg', 10, { systolic: 200, diastolic: 120 }); // too old for the average
    const person = await row('ov-avg');
    expect(person.latest?.values).toEqual({ systolic: 120, diastolic: 80 });
    expect(person.recordedToday).toBe(true);
    expect(person.avg7).toEqual({ systolic: 124, diastolic: 81 });
    expect(person.outOfRange7).toBe(0);
  });

  it('still reports the newest reading when it is older than a week', async () => {
    await addPerson('ov-old');
    await addReading('ov-old', 20, { systolic: 118, diastolic: 76 });
    const person = await row('ov-old');
    expect(person.latest?.values.systolic).toBe(118);
    expect(person.recordedToday).toBe(false);
    expect(person.avg7).toEqual({});
  });

  it('ignores deleted readings', async () => {
    await addPerson('ov-deleted');
    await addReading('ov-deleted', 0, { systolic: 190, diastolic: 110 }, true);
    await addReading('ov-deleted', 2, { systolic: 118, diastolic: 76 });
    const person = await row('ov-deleted');
    expect(person.latest?.values.systolic).toBe(118);
    expect(person.needsAttention).toBe(false);
  });

  it('needs attention when the newest reading is out of range', async () => {
    await addPerson('ov-high');
    await addReading('ov-high', 0, { systolic: 150, diastolic: 95 });
    expect(await row('ov-high')).toMatchObject({ outOfRange7: 1, needsAttention: true });
  });

  it('needs attention after three out-of-range readings in a week, even if the newest is fine', async () => {
    await addPerson('ov-three');
    for (const daysAgo of [1, 2, 3])
      await addReading('ov-three', daysAgo, { systolic: 150, diastolic: 90 });
    await addReading('ov-three', 0, { systolic: 120, diastolic: 80 });
    expect(await row('ov-three')).toMatchObject({ outOfRange7: 3, needsAttention: true });
  });

  it('counts missed days from the first reading, and not today', async () => {
    await addPerson('ov-missed'); // started 6 days ago, nothing since
    await addReading('ov-missed', 6, { systolic: 118, diastolic: 76 });
    const missed = await row('ov-missed');
    expect(missed).toMatchObject({ recordedToday: false, missedDays7: 5, needsAttention: true });

    await addPerson('ov-new'); // started yesterday: nothing is "missed" before that
    await addReading('ov-new', 1, { systolic: 118, diastolic: 76 });
    expect(await row('ov-new')).toMatchObject({ missedDays7: 0, needsAttention: false });
  });

  it('puts people who need attention first, then the newest data, and people with no data last', async () => {
    await addPerson('ov-s-alarm', { name: 'Alarm' });
    await addReading('ov-s-alarm', 5, { systolic: 160, diastolic: 100 });
    await addPerson('ov-s-new', { name: 'Newer' });
    await addReading('ov-s-new', 0, { systolic: 118, diastolic: 76 });
    await addPerson('ov-s-older', { name: 'Older' });
    await addReading('ov-s-older', 1, { systolic: 118, diastolic: 76 });
    await addPerson('ov-s-none', { name: 'None' });

    const order = (await overview()).map((p) => p.person.id).filter((id) => id.startsWith('ov-s-'));
    expect(order).toEqual(['ov-s-alarm', 'ov-s-new', 'ov-s-older', 'ov-s-none']);
  });

  it('counts a day by the Phnom Penh calendar, not UTC', async () => {
    // 20:00 UTC on the 19th is 03:00 on the 20th in Phnom Penh: that is already "today"
    await addPerson('ov-tz');
    const id = newId();
    await db
      .insert(readings)
      .values({
        id,
        patientId: 'ov-tz',
        enteredBy: 'ov-tz',
        measuredAt: '2026-12-19T20:00:00.000Z',
      });
    await db.insert(readingValues).values({ readingId: id, fieldKey: 'systolic', value: 118 });
    expect((await row('ov-tz')).recordedToday).toBe(true);
  });
});
