-- E-Health Monitoring App: Mobile SQLite Schema (sqflite on Flutter)

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS local_users (
  id TEXT PRIMARY KEY,
  role TEXT NOT NULL CHECK (role IN ('user', 'admin', 'patient', 'caretaker', 'family', 'doctor')),
  name_en TEXT NOT NULL,
  name_km TEXT NOT NULL,
  phone TEXT NOT NULL DEFAULT '',
  suspended_at TEXT,
  age INTEGER,
  conditions_en TEXT,
  conditions_km TEXT,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS local_patient_links (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  permission TEXT NOT NULL DEFAULT 'read' CHECK (permission IN ('read', 'write')),
  relation TEXT NOT NULL DEFAULT 'family' CHECK (relation IN ('doctor', 'caretaker', 'family')),
  status TEXT NOT NULL CHECK (status IN ('active', 'pending', 'revoked')),
  initiated_by_patient INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS local_links_patient_idx ON local_patient_links (patient_id);

CREATE TABLE IF NOT EXISTS local_custom_fields (
  id TEXT PRIMARY KEY,
  name_en TEXT NOT NULL,
  name_km TEXT NOT NULL,
  unit TEXT NOT NULL,
  decimals INTEGER NOT NULL DEFAULT 0,
  min_value REAL NOT NULL,
  max_value REAL NOT NULL,
  normal_min REAL,
  normal_max REAL,
  built_in INTEGER NOT NULL DEFAULT 0,
  active INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS local_readings (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL,
  entered_by TEXT NOT NULL,
  measured_at TEXT NOT NULL,
  method TEXT NOT NULL DEFAULT 'manual' CHECK (method IN ('manual', 'ocr')),
  note TEXT,
  photo_uri TEXT,
  local_photo_path TEXT,
  photo_status TEXT CHECK (photo_status IN ('pending', 'accepted', 'rejected')),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  deleted_at TEXT,
  sync_status TEXT NOT NULL DEFAULT 'synced' CHECK (sync_status IN ('synced', 'pending_create', 'pending_update', 'pending_delete'))
);

CREATE INDEX IF NOT EXISTS local_readings_patient_idx ON local_readings (patient_id, measured_at);
CREATE INDEX IF NOT EXISTS local_readings_sync_idx ON local_readings (sync_status);

CREATE TABLE IF NOT EXISTS local_reading_values (
  reading_id TEXT NOT NULL REFERENCES local_readings(id) ON DELETE CASCADE,
  field_key TEXT NOT NULL,
  value REAL NOT NULL,
  PRIMARY KEY (reading_id, field_key)
);

CREATE TABLE IF NOT EXISTS local_doctor_notes (
  id TEXT PRIMARY KEY,
  patient_id TEXT NOT NULL,
  author_id TEXT NOT NULL,
  text TEXT NOT NULL,
  created_at TEXT NOT NULL,
  deleted_at TEXT
);

CREATE INDEX IF NOT EXISTS local_notes_patient_idx ON local_doctor_notes (patient_id, created_at);

CREATE TABLE IF NOT EXISTS local_reminders (
  patient_id TEXT PRIMARY KEY,
  enabled INTEGER NOT NULL DEFAULT 1,
  minutes_after_midnight INTEGER NOT NULL DEFAULT 390,
  updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'synced' CHECK (sync_status IN ('synced', 'pending_update'))
);

CREATE TABLE IF NOT EXISTS sync_meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
