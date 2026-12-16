import { rmSync } from 'node:fs';
import { config } from '../../config';
import { runSeeds, runStartups } from '../../modules';
import { closeDb, getDb, runMigrations } from '../db';

if (config.NODE_ENV === 'production') {
  console.error('db:reset refuses to run when NODE_ENV=production');
  process.exit(1);
}

if (!config.DATABASE_URL && config.DB_FILE !== ':memory:') {
  rmSync(config.DB_FILE, { recursive: true, force: true });
}

const db = getDb();
await runMigrations(db);
await runStartups(db);
await runSeeds(db);
await closeDb(db);
console.log(`reset ${config.DATABASE_URL ? 'postgres' : config.DB_FILE}`);
