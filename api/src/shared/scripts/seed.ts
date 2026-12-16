import { config } from '../../config';
import { runSeeds, runStartups } from '../../modules';
import { closeDb, getDb, runMigrations } from '../db';

const db = getDb();
await runMigrations(db);
await runStartups(db);
await runSeeds(db);
await closeDb(db);
console.log(`seeded ${config.DATABASE_URL ? 'postgres' : config.DB_FILE}`);
