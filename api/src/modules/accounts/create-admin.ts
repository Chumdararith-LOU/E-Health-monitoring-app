// The only way to make an admin account (besides the demo seed).

import { eq } from 'drizzle-orm';
import { z } from 'zod';
import type { Db } from '../../shared/db';
import { hashPassword } from './password';
import { users } from './schema';

const input = z.object({
  email: z.string().trim().toLowerCase().pipe(z.email()),
  name: z.string().trim().min(1).max(100),
  password: z.string().min(12, 'the admin password needs at least 12 characters').max(200),
});

export async function createAdmin(db: Db, values: z.input<typeof input>): Promise<string> {
  const { email, name, password } = input.parse(values);
  const [taken] = await db.select({ id: users.id }).from(users).where(eq(users.email, email));
  if (taken) throw new Error(`${email} already has an account; use another email for the admin`);
  const [row] = await db
    .insert(users)
    .values({
      role: 'admin',
      nameEn: name,
      nameKm: name,
      email,
      passwordHash: await hashPassword(password),
      emailVerifiedAt: new Date().toISOString(),
    })
    .returning({ id: users.id });
  return row.id;
}
