import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { sql } from 'drizzle-orm';
import { describe, expect, it, vi } from 'vitest';
import { type AppModule, runSeeds, runStartups, toAppModule } from '../modules';
import { closeDb, createDb, type Db, runMigrations } from './db';

describe('createDb', () => {
  it("opens ':memory:' with embedded PGlite", async () => {
    const db = createDb(':memory:');
    const res = (await db.execute(sql`select 1 as ok`)) as { rows: Array<{ ok: number }> };
    expect(res.rows[0]).toEqual({ ok: 1 });
    await closeDb(db);
  });
});

describe('runMigrations', () => {
  it('skips without an error when there are no migrations yet', async () => {
    const emptyFolder = mkdtempSync(join(tmpdir(), 'ehealth-migrations-'));
    const log = vi.spyOn(console, 'log').mockImplementation(() => {});
    const db = createDb(':memory:');
    try {
      await expect(runMigrations(db, emptyFolder)).resolves.toBeUndefined();
      expect(log).toHaveBeenCalledWith('no migrations yet');
    } finally {
      await closeDb(db);
      log.mockRestore();
      rmSync(emptyFolder, { recursive: true });
    }
  });
});

describe('module hooks', () => {
  it('runStartups and runSeeds call the hooks in order and skip missing ones', async () => {
    const db = createDb(':memory:');
    const calls: string[] = [];
    const hook = (name: string) => async (received: Db) => {
      expect(received).toBe(db);
      calls.push(name);
    };
    const fakeModules: AppModule[] = [
      toAppModule('a', { aRouter: {}, startup: hook('a.startup'), seed: hook('a.seed') }),
      toAppModule('b', { bRouter: {} }),
      toAppModule('c', { startup: hook('c.startup') }),
      toAppModule('d', { seed: hook('d.seed'), startup: 'not a function' }),
    ];

    await runStartups(db, fakeModules);
    await runSeeds(db, fakeModules);

    expect(calls).toEqual(['a.startup', 'c.startup', 'a.seed', 'd.seed']);
    await closeDb(db);
  });

  it('migrations, startups, and seeds run cleanly and are safe to run twice', async () => {
    const db = createDb(':memory:');
    await runMigrations(db);
    await runStartups(db);
    await runSeeds(db);

    const counts = async () => {
      const entries = await Promise.all(
        [
          'users',
          'patient_links',
          'invite_codes',
          'doctor_notes',
          'custom_fields',
          'readings',
          'reading_values',
          'reminders',
        ].map(async (table) => {
          const res = (await db.execute(
            sql.raw(`SELECT count(*)::int AS n FROM ${table}`),
          )) as { rows: Array<{ n: number }> };
          return [table, res.rows[0].n] as const;
        }),
      );
      return Object.fromEntries(entries);
    };

    const first = await counts();
    expect(first.users).toBeGreaterThanOrEqual(18);
    expect(first.patient_links).toBeGreaterThanOrEqual(15);
    expect(first.custom_fields).toBe(5);
    expect(first.readings).toBeGreaterThan(300);
    expect(first.reading_values).toBeGreaterThan(1200);
    expect(first.reminders).toBe(11);

    // Running startups and seeds a second time must not duplicate rows or throw.
    await runStartups(db);
    await runSeeds(db);
    expect(await counts()).toEqual(first);
    await closeDb(db);
  });
});
