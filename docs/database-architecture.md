# Database Architecture & Offline Sync Spec

## 1. Overview

Our E-Health Monitoring App uses two databases with clear jobs:

1. **PostgreSQL (`team4-rds-pg` on AWS RDS)** is the main server database behind the Express API. Both the React web portal and the Flutter mobile app sync with it.
2. **SQLite (`ehealth_local.db` via `sqflite` in Flutter)** runs on the patient, caretaker, or family member's phone so they can view past readings and record new ones when there is no internet.

For local backend development and automated tests without Docker, the Express API automatically runs **PGlite** (embedded PostgreSQL in Node.js) whenever `DATABASE_URL` is not set.

## 2. Table Comparison (PostgreSQL vs Mobile SQLite)

| Table | AWS PostgreSQL (Server) | Mobile SQLite (`ehealth_local.db`) | Notes |
| --- | :---: | :---: | --- |
| `users` | Yes | Yes (`local_users`) | Only self and linked patients are cached on the phone |
| `patient_links` | Yes | Yes (`local_patient_links`) | Stores own active links; revoked links wipe local patient rows |
| `invite_codes` | Yes | No | Server-only security codes |
| `auth_codes` | Yes | No | Server-only email verification and password reset codes |
| `doctor_notes` | Yes | Yes (`local_doctor_notes`) | Read-only cache on phone, supports `deleted_at` |
| `custom_fields` | Yes | Yes (`local_custom_fields`) | Cached so offline entry validates safe min and max limits |
| `readings` | Yes | Yes (`local_readings`) | Read and write on both; phone adds `sync_status` and `local_photo_path` |
| `reading_values` | Yes | Yes (`local_reading_values`) | Composite PK `(reading_id, field_key)` |
| `reminders` | Yes | Yes (`local_reminders`) | Read and write on both; phone tracks `sync_status` |
| `sync_meta` | No | Yes (`sync_meta`) | Phone-only key/value store (`last_pulled_at`, `current_user_id`) |

Full SQL reference files:
- PostgreSQL DDL: [docs/db/schema.postgres.sql](db/schema.postgres.sql)
- Mobile SQLite DDL: [docs/db/schema.sqlite.sql](db/schema.sqlite.sql)

## 3. Synchronization Protocol

1. **Client-generated UUIDs (zero duplicates):** When a patient or caretaker records a reading offline, Flutter generates the UUID immediately and saves it in `local_readings` with `sync_status = 'pending_create'`. When the phone pushes that reading later, PostgreSQL uses `ON CONFLICT (id) DO UPDATE`, so retries never create duplicate rows.
2. **Soft deletes (`deleted_at`) and Last-Write-Wins (`updated_at`):** Deleting a reading sets `deleted_at` and `updated_at` instead of hard-deleting the row. That way other devices remove the reading on their next pull. Edits compare `updated_at` timestamps so newer changes win.
3. **Push endpoint (`POST /api/v1/sync/push`):**
   - Phone sends pending `readings` (creates, updates, soft deletes) and `reminders`.
   - Server checks JWT auth (rejects suspended accounts immediately), `canView(user, patientId)`, write permission (`admin`, owner, or active `patient_links.permission = 'write'`), and safe `custom_fields` limits.
   - Server returns `acceptedReadingIds`, `rejectedReadings`, `acceptedReminderPatientIds`, and `rejectedReminders`.
   - Accepted rows are marked `synced` in `local_readings` and `local_reminders`.
4. **Pull endpoint (`GET /api/v1/sync/pull?since=<ISO>`):**
   - Server returns `serverTime`, `revokedPatientIds`, and updated rows (`users`, `links`, `customFields`, `readings`, `doctorNotes`, `reminders`) for patients the user can access.
   - Phone applies those rows into SQLite and saves `last_pulled_at = serverTime` in `sync_meta`.
5. **Privacy wipe (NFR-03):** If a patient revokes a link, `revokedPatientIds` tells the phone to delete that patient's cached readings, notes, links, and user row from SQLite immediately. Signing out also clears cached patient data.
6. **Offline meter photo queue:** When a meter photo is taken offline, SQLite keeps `local_photo_path` on `local_readings`. When back online, the phone uploads the file to S3 `incoming/`, `team4-check-photo` Lambda validates it, and the reading updates `photo_uri` and `photo_status`.

## 4. Environment Variables

| Variable | Where | Purpose |
| --- | --- | --- |
| `DATABASE_URL` | AWS EC2 / Prod | PostgreSQL connection string for `team4-rds-pg` |
| `DATABASE_SSL` | AWS EC2 / Prod | Set `true` when RDS requires TLS |
| `DB_FILE` | Local dev / tests | Local PGlite directory (default `./data/pglite`, or `:memory:` in tests) when `DATABASE_URL` is unset |
