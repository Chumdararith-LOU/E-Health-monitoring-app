// Readings module PostgreSQL schema (custom fields, readings, flexible reading values, morning reminders).
// Foreign keys to `users` are imported only via accounts' public `index.ts`.

import {
  boolean,
  doublePrecision,
  index,
  integer,
  pgTable,
  primaryKey,
  text,
} from 'drizzle-orm/pg-core';
import { newId } from '../../shared/ids';
import { users } from '../accounts';

const nowIso = () => new Date().toISOString();

export const customFields = pgTable('custom_fields', {
  id: text('id').primaryKey(), // stable field key: systolic, diastolic, pulse, glucose, weight, ...
  nameEn: text('name_en').notNull(),
  nameKm: text('name_km').notNull(),
  unit: text('unit').notNull(),
  decimals: integer('decimals').notNull().default(0),
  minValue: doublePrecision('min_value').notNull(),
  maxValue: doublePrecision('max_value').notNull(),
  normalMin: doublePrecision('normal_min'),
  normalMax: doublePrecision('normal_max'),
  builtIn: boolean('built_in').notNull().default(false),
  active: boolean('active').notNull().default(true),
  createdAt: text('created_at').notNull().$defaultFn(nowIso),
  updatedAt: text('updated_at').notNull().$defaultFn(nowIso),
});

export const readings = pgTable(
  'readings',
  {
    id: text('id').primaryKey().$defaultFn(newId),
    patientId: text('patient_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    enteredBy: text('entered_by')
      .notNull()
      .references(() => users.id, { onDelete: 'restrict' }),
    measuredAt: text('measured_at').notNull(),
    method: text('method', { enum: ['manual', 'ocr'] }).notNull().default('manual'),
    note: text('note'),
    photoUri: text('photo_uri'),
    photoStatus: text('photo_status', { enum: ['pending', 'accepted', 'rejected'] }),
    createdAt: text('created_at').notNull().$defaultFn(nowIso),
    updatedAt: text('updated_at').notNull().$defaultFn(nowIso),
    deletedAt: text('deleted_at'),
  },
  (t) => [
    index('readings_patient_measured_idx').on(t.patientId, t.measuredAt),
    index('readings_updated_idx').on(t.updatedAt),
  ],
);

export const readingValues = pgTable(
  'reading_values',
  {
    readingId: text('reading_id')
      .notNull()
      .references(() => readings.id, { onDelete: 'cascade' }),
    fieldKey: text('field_key')
      .notNull()
      .references(() => customFields.id, { onDelete: 'restrict' }),
    value: doublePrecision('value').notNull(),
  },
  (t) => [
    primaryKey({ columns: [t.readingId, t.fieldKey] }),
    index('reading_values_field_key_idx').on(t.fieldKey),
  ],
);

export const reminders = pgTable('reminders', {
  patientId: text('patient_id')
    .primaryKey()
    .references(() => users.id, { onDelete: 'cascade' }),
  enabled: boolean('enabled').notNull().default(true),
  minutesAfterMidnight: integer('minutes_after_midnight').notNull().default(6 * 60 + 30),
  updatedAt: text('updated_at').notNull().$defaultFn(nowIso),
});
