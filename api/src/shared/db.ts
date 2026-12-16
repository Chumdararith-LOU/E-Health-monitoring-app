import { existsSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import type { PgDatabase, PgQueryResultHKT } from 'drizzle-orm/pg-core';
import { drizzle as drizzleNodePg } from 'drizzle-orm/node-postgres';
import { migrate as migrateNodePg } from 'drizzle-orm/node-postgres/migrator';
import { drizzle as drizzlePglite } from 'drizzle-orm/pglite';
import { migrate as migratePglite } from 'drizzle-orm/pglite/migrator';
import { Pool } from 'pg';
import { apiDir, config } from '../config';

export type Db = PgDatabase<PgQueryResultHKT, Record<string, never>> & {
  $driver: 'pg' | 'pglite';
  $close: () => Promise<void>;
};

const migrationsFolder = join(apiDir, 'drizzle');

function isPostgresUrl(target: string): boolean {
  return target.startsWith('postgres://') || target.startsWith('postgresql://');
}

export function createDb(target: string = config.DATABASE_URL ?? config.DB_FILE): Db {
  if (isPostgresUrl(target)) {
    const pool = new Pool({
      connectionString: target,
      ssl: config.DATABASE_SSL ? { rejectUnauthorized: false } : undefined,
    });
    const db = drizzleNodePg(pool) as unknown as Db;
    db.$driver = 'pg';
    db.$close = () => pool.end();
    return db;
  }

  if (target !== ':memory:') mkdirSync(target, { recursive: true });
  const pglite = new PGlite(target === ':memory:' ? undefined : target);
  const db = drizzlePglite(pglite) as unknown as Db;
  db.$driver = 'pglite';
  db.$close = () => pglite.close();
  return db;
}

export async function closeDb(db: Db): Promise<void> {
  await db.$close();
}

export async function runMigrations(db: Db, folder = migrationsFolder): Promise<void> {
  if (!existsSync(join(folder, 'meta', '_journal.json'))) {
    console.log('no migrations yet');
    return;
  }
  if (db.$driver === 'pg') {
    await migrateNodePg(db as unknown as Parameters<typeof migrateNodePg>[0], {
      migrationsFolder: folder,
    });
  } else {
    await migratePglite(db as unknown as Parameters<typeof migratePglite>[0], {
      migrationsFolder: folder,
    });
  }
}

let shared: Db | undefined;

// The app's database, opened on first use (importing this file opens nothing).
export function getDb(): Db {
  shared ??= createDb(config.DATABASE_URL ?? config.DB_FILE);
  return shared;
}
