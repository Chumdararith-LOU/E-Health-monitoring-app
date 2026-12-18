import { existsSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { z } from 'zod';

// The api/ folder. src/config.ts and the bundled dist/server.js both sit one level below it,
// so .env, DB_FILE and drizzle/ resolve the same from any working directory.
export const apiDir = fileURLToPath(new URL('..', import.meta.url));

const envFile = join(apiDir, '.env');
if (existsSync(envFile)) process.loadEnvFile(envFile);

const DEV_JWT_SECRET = 'dev-only-jwt-secret-not-for-production';

const schema = z
  .object({
    PORT: z.coerce.number().int().positive().default(3000),
    NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
    DATABASE_URL: z.string().min(1).optional(),
    DATABASE_SSL: z.stringbool().default(false),
    DB_FILE: z.string().min(1).default('./data/pglite'),
    JWT_SECRET: z.string().min(1).optional(),
    DEV_LOGIN: z.stringbool().optional(),
    SEED_DEMO: z.stringbool().default(false),
    CORS_ORIGIN: z.string().min(1).default('http://localhost:5173'),
    WEB_DIST_DIR: z.string().min(1).optional(),
    // Email (verification and password reset codes). When false, codes are printed in the console.
    MAIL_ENABLED: z.stringbool().default(false),
    RESEND_API_KEY: z.string().min(1).optional(),
    MAIL_FROM: z.string().min(1).optional(),
    // Doctor documents. local: a private folder (development). s3: a private bucket.
    STORAGE_DRIVER: z.enum(['local', 's3']).default('local'),
    STORAGE_DIR: z.string().min(1).default('./data/documents'),
    S3_BUCKET: z.string().min(1).optional(),
    AWS_REGION: z.string().min(1).default('us-east-1'),
    S3_ENDPOINT: z.string().min(1).optional(), // for MinIO or LocalStack
  })
  .superRefine((env, ctx) => {
    if (env.NODE_ENV === 'production' && !env.JWT_SECRET) {
      ctx.addIssue({ code: 'custom', path: ['JWT_SECRET'], message: 'required in production' });
    }
    if (env.STORAGE_DRIVER === 's3' && !env.S3_BUCKET) {
      ctx.addIssue({
        code: 'custom',
        path: ['S3_BUCKET'],
        message: 'required when STORAGE_DRIVER=s3',
      });
    }
    if (env.MAIL_ENABLED) {
      for (const name of ['RESEND_API_KEY', 'MAIL_FROM'] as const) {
        if (!env[name]) {
          ctx.addIssue({
            code: 'custom',
            path: [name],
            message: 'required when MAIL_ENABLED=true',
          });
        }
      }
    }
  })
  .transform((env) => ({
    ...env,
    STORAGE_DIR: resolve(apiDir, env.STORAGE_DIR),
    DB_FILE: env.DB_FILE === ':memory:' ? env.DB_FILE : resolve(apiDir, env.DB_FILE),
    JWT_SECRET: env.JWT_SECRET ?? DEV_JWT_SECRET,
    DEV_LOGIN:
      env.NODE_ENV === 'production' ? false : (env.DEV_LOGIN ?? env.NODE_ENV === 'development'),
    WEB_DIST_DIR: env.WEB_DIST_DIR ? resolve(apiDir, env.WEB_DIST_DIR) : undefined,
  }));

const parsed = schema.safeParse(process.env);
if (!parsed.success) {
  console.error(`Invalid environment:\n${z.prettifyError(parsed.error)}`);
  process.exit(1);
}

export const config = parsed.data;
export type Config = typeof config;
