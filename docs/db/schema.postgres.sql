-- E-Health Monitoring App: PostgreSQL 16 Schema (AWS RDS team4-rds-pg)

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  role TEXT NOT NULL CHECK (role IN ('patient', 'caretaker', 'family', 'doctor', 'admin')),
  name_en TEXT NOT NULL,
  name_km TEXT NOT NULL,
  phone TEXT UNIQUE,
  email TEXT UNIQUE,
  password_hash TEXT NOT NULL,
  email_verified_at TEXT,
  preferred_lang TEXT NOT NULL DEFAULT 'km' CHECK (preferred_lang IN ('km', 'en')),
  age INTEGER,
  conditions_en TEXT,
  conditions_km TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS users_role_idx ON users (role);

CREATE TABLE IF NOT EXISTS patient_links (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  relation TEXT NOT NULL CHECK (relation IN ('doctor', 'caretaker', 'family')),
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('active', 'pending', 'revoked')),
  initiated_by_patient BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS patient_links_patient_user_uidx ON patient_links (patient_id, user_id);
CREATE INDEX IF NOT EXISTS patient_links_user_status_idx ON patient_links (user_id, status);

CREATE TABLE IF NOT EXISTS invite_codes (
  code TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  relation TEXT NOT NULL CHECK (relation IN ('doctor', 'caretaker', 'family')),
  expires_at TEXT NOT NULL,
  used_at TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS invite_codes_patient_idx ON invite_codes (patient_id);

CREATE TABLE IF NOT EXISTS doctor_notes (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  author_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  text TEXT NOT NULL,
  created_at TEXT NOT NULL,
  deleted_at TEXT
);

CREATE INDEX IF NOT EXISTS doctor_notes_patient_created_idx ON doctor_notes (patient_id, created_at);

CREATE TABLE IF NOT EXISTS auth_codes (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  purpose TEXT NOT NULL CHECK (purpose IN ('verify_email', 'reset_password')),
  code_hash TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  expires_at TEXT NOT NULL,
  used_at TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS auth_codes_user_purpose_idx ON auth_codes (user_id, purpose);

CREATE TABLE IF NOT EXISTS custom_fields (
  id TEXT PRIMARY KEY,
  name_en TEXT NOT NULL,
  name_km TEXT NOT NULL,
  unit TEXT NOT NULL,
  decimals INTEGER NOT NULL DEFAULT 0,
  min_value DOUBLE PRECISION NOT NULL,
  max_value DOUBLE PRECISION NOT NULL,
  normal_min DOUBLE PRECISION,
  normal_max DOUBLE PRECISION,
  built_in BOOLEAN NOT NULL DEFAULT FALSE,
  active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS readings (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  entered_by TEXT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  measured_at TEXT NOT NULL,
  method TEXT NOT NULL DEFAULT 'manual' CHECK (method IN ('manual', 'ocr')),
  note TEXT,
  photo_uri TEXT,
  photo_status TEXT CHECK (photo_status IN ('pending', 'accepted', 'rejected')),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  deleted_at TEXT
);

CREATE INDEX IF NOT EXISTS readings_patient_measured_idx ON readings (patient_id, measured_at);
CREATE INDEX IF NOT EXISTS readings_updated_idx ON readings (updated_at);

CREATE TABLE IF NOT EXISTS reading_values (
  reading_id TEXT NOT NULL REFERENCES readings(id) ON DELETE CASCADE,
  field_key TEXT NOT NULL REFERENCES custom_fields(id) ON DELETE RESTRICT,
  value DOUBLE PRECISION NOT NULL,
  PRIMARY KEY (reading_id, field_key)
);

CREATE INDEX IF NOT EXISTS reading_values_field_key_idx ON reading_values (field_key);

CREATE TABLE IF NOT EXISTS reminders (
  patient_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  enabled BOOLEAN NOT NULL DEFAULT TRUE,
  minutes_after_midnight INTEGER NOT NULL DEFAULT 390,
  updated_at TEXT NOT NULL
);
