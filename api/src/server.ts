import { createApp } from './app';
import { config } from './config';
import { runSeeds, runStartups } from './modules';
import { getDb, runMigrations } from './shared/db';

const db = getDb();
await runMigrations(db);
await runStartups(db);
if (config.SEED_DEMO) {
  await runSeeds(db);
}

createApp().listen(config.PORT, () => {
  console.log(`ehealth-api listening on http://localhost:${config.PORT} (${config.NODE_ENV})`);
});
