// Accounts module PostgreSQL schema (users, care-team links, invite codes, doctor notes, auth codes).

import { sql } from 'drizzle-orm';
import { boolean, index, integer, pgTable, text, uniqueIndex } from 'drizzle-orm/pg-core';
import { newId } from '../../shared/ids';

const nowIso = () => new Date().toISOString();

export const users = pgTable(
  'users',
  {
    id: text('id').primaryKey().$defaultFn(newId),
    role: text('role', { enum: ['user', 'doctor', 'admin'] }).notNull(),
    nameEn: text('name_en').notNull(),
    nameKm: text('name_km').notNull(),
    phone: text('phone').unique(),
    email: text('email').unique(),
    passwordHash: text('password_hash').notNull(),
    emailVerifiedAt: text('email_verified_at'), // null until the email code is confirmed
    suspendedAt: text('suspended_at'), // set by an admin; the account cannot sign in or use the API
    preferredLang: text('preferred_lang', { enum: ['km', 'en'] })
      .notNull()
      .default('km'),
    age: integer('age'),
    conditionsEn: text('conditions_en'),
    conditionsKm: text('conditions_km'),
    createdAt: text('created_at').notNull().$defaultFn(nowIso),
    updatedAt: text('updated_at').notNull().$defaultFn(nowIso),
  },
  (t) => [index('users_role_idx').on(t.role)],
);

export const patientLinks = pgTable(
  'patient_links',
  {
    id: text('id').primaryKey().$defaultFn(newId),
    patientId: text('patient_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    userId: text('user_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    status: text('status', { enum: ['active', 'pending', 'revoked'] })
      .notNull()
      .default('pending'),
    // read: view records. write: also log readings for the owner (patientId).
    permission: text('permission', { enum: ['read', 'write'] })
      .notNull()
      .default('read'),
    initiatedByPatient: boolean('initiated_by_patient').notNull().default(false),
    createdAt: text('created_at').notNull().$defaultFn(nowIso),
    updatedAt: text('updated_at').notNull().$defaultFn(nowIso),
  },
  (t) => [
    uniqueIndex('patient_links_patient_user_uidx').on(t.patientId, t.userId),
    index('patient_links_user_status_idx').on(t.userId, t.status),
  ],
);

export const inviteCodes = pgTable(
  'invite_codes',
  {
    code: text('code').primaryKey(),
    patientId: text('patient_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    expiresAt: text('expires_at').notNull(),
    usedAt: text('used_at'),
    createdAt: text('created_at').notNull().$defaultFn(nowIso),
  },
  (t) => [index('invite_codes_patient_idx').on(t.patientId)],
);

export const doctorNotes = pgTable(
  'doctor_notes',
  {
    id: text('id').primaryKey().$defaultFn(newId),
    patientId: text('patient_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    authorId: text('author_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    text: text('text').notNull(),
    createdAt: text('created_at').notNull().$defaultFn(nowIso),
    deletedAt: text('deleted_at'),
  },
  (t) => [index('doctor_notes_patient_created_idx').on(t.patientId, t.createdAt)],
);

// One-time 6-digit codes sent by email (verify email, reset password).
// Only a hash of the code is stored. A user has at most one open code per purpose.
export const authCodes = pgTable(
  'auth_codes',
  {
    id: text('id').primaryKey().$defaultFn(newId),
    userId: text('user_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    purpose: text('purpose', { enum: ['verify_email', 'reset_password'] }).notNull(),
    codeHash: text('code_hash').notNull(),
    attempts: integer('attempts').notNull().default(0),
    expiresAt: text('expires_at').notNull(),
    usedAt: text('used_at'),
    createdAt: text('created_at').notNull().$defaultFn(nowIso),
  },
  (t) => [index('auth_codes_user_purpose_idx').on(t.userId, t.purpose)],
);

// A user asking to become a doctor, with a photo or PDF of their licence. An admin decides.
// The file itself is in the document store (local folder or S3); only its key is kept here.
export const doctorApplications = pgTable(
  'doctor_applications',
  {
    id: text('id').primaryKey().$defaultFn(newId),
    userId: text('user_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    licenseNo: text('license_no').notNull(),
    documentKey: text('document_key').notNull(),
    documentMime: text('document_mime').notNull(),
    documentSize: integer('document_size').notNull(),
    status: text('status', { enum: ['pending', 'approved', 'rejected'] })
      .notNull()
      .default('pending'),
    rejectReason: text('reject_reason'),
    reviewedBy: text('reviewed_by').references(() => users.id, { onDelete: 'set null' }),
    reviewedAt: text('reviewed_at'),
    createdAt: text('created_at').notNull().$defaultFn(nowIso),
    updatedAt: text('updated_at').notNull().$defaultFn(nowIso),
  },
  (t) => [
    // one open application per person
    uniqueIndex('doctor_applications_one_pending_uidx')
      .on(t.userId)
      .where(sql`${t.status} = 'pending'`),
    index('doctor_applications_status_idx').on(t.status, t.createdAt),
  ],
);
