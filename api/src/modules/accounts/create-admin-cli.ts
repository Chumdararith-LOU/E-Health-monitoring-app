// pnpm --filter @ehealth/api admin:create <email> "<name>"
// The password is asked for (or read from ADMIN_PASSWORD), so it stays out of the shell history.
// With the embedded database, stop `pnpm dev` first: only one process can open it.

import { createInterface } from 'node:readline';
import { Writable } from 'node:stream';
import { getDb, runMigrations } from '../../shared/db';
import { createAdmin } from './create-admin';

function askHidden(question: string): Promise<string> {
  process.stdout.write(question);
  const silent = new Writable({ write: (_chunk, _encoding, done) => done() });
  const rl = createInterface({ input: process.stdin, output: silent, terminal: true });
  return new Promise((resolve) =>
    rl.question('', (answer) => {
      rl.close();
      process.stdout.write('\n');
      resolve(answer);
    }),
  );
}

const [email, name] = process.argv.slice(2).filter((arg) => arg !== '--');
if (!email || !name) {
  console.error('usage: pnpm --filter @ehealth/api admin:create <email> "<name>"');
  process.exit(1);
}

const password =
  process.env.ADMIN_PASSWORD ?? (await askHidden('Admin password (12+ characters): '));
const db = getDb();
try {
  await runMigrations(db);
  await createAdmin(db, { email, name, password });
  console.log(`admin ${email} created`);
} catch (error) {
  console.error(error instanceof Error ? error.message : error);
  process.exitCode = 1;
} finally {
  await db.$close();
}
