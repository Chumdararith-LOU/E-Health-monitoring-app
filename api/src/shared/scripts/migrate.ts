import { config } from '../../config';
import { closeDb, getDb, runMigrations } from '../db';

const db = getDb();
await runMigrations(db);
await closeDb(db);
console.log(`migrated ${config.DATABASE_URL ? 'postgres' : config.DB_FILE}`);
