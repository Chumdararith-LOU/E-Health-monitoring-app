# Database Schema (PostgreSQL + Mobile SQLite)

The Express API uses **PostgreSQL** (`team4-rds-pg` on AWS RDS in production, or embedded PGlite locally when `DATABASE_URL` is unset). The Flutter mobile app uses **SQLite** (`sqflite`) on the phone for offline viewing and recording.

See [docs/database-architecture.md](database-architecture.md) for the full sync design, [docs/db/schema.postgres.sql](db/schema.postgres.sql) for PostgreSQL DDL, and [docs/db/schema.sqlite.sql](db/schema.sqlite.sql) for Mobile SQLite DDL.

Each API module owns its own `schema.ts`. Cross-module foreign keys import tables **only** through the owning module's `index.ts`.

## Entity Relationship Overview

```mermaid
erDiagram
    users ||--o{ patient_links : "patient_id / user_id"
    users ||--o{ invite_codes : "patient_id"
    users ||--o{ doctor_notes : "patient_id / author_id"
    users ||--o{ auth_codes : "user_id"
    users ||--o{ readings : "patient_id / entered_by"
    users ||--o| reminders : "patient_id"
    readings ||--o{ reading_values : "reading_id"
    custom_fields ||--o{ reading_values : "field_key"
```

## Tables by Module

### 1. `accounts` (`api/src/modules/accounts/schema.ts`)

| Table | Purpose | Key Columns |
| --- | --- | --- |
| `users` | Everyone who signs in; `role` is `user`, `doctor` or `admin` | `id` (PK), `role`, `name_en`, `name_km`, `phone` (unique), `email` (unique), `password_hash`, `email_verified_at`, `suspended_at`, `preferred_lang`, `age`, `conditions_en`, `conditions_km`, `created_at`, `updated_at` |
| `patient_links` | Controls who can view a patient (`canView`) | `id` (PK), `patient_id` (owner), `user_id`, `permission` (`read`/`write`), `status` (`active`/`pending`/`revoked`), `initiated_by_patient`, `created_at`, `updated_at` |
| `invite_codes` | Sharing secrets, one use: 6-digit code (10 minutes) or link token (24 hours) (US-03) | `code` (PK), `patient_id` (owner), `expires_at`, `used_at`, `created_at` |
| `doctor_notes` | Clinical notes on a patient's report (US-19) | `id` (PK), `patient_id`, `author_id`, `text`, `created_at`, `deleted_at` |
| `auth_codes` | 6-digit email codes to verify email or reset password (US-01) | `id` (PK), `user_id`, `purpose`, `code_hash`, `attempts`, `expires_at`, `used_at`, `created_at` |
| `doctor_applications` | A user asking to become a doctor; an admin decides (US-12) | `id` (PK), `user_id`, `license_no`, `document_key`, `document_mime`, `document_size`, `status` (`pending`/`approved`/`rejected`), `reject_reason`, `reviewed_by`, `reviewed_at`, `created_at`, `updated_at`. One `pending` row per user. The file is in the document store, not the database |

An account is a `user`, a `doctor` or an `admin`. A doctor is a user whose licence an admin approved. A `patient_links` row shares the owner's data (`patient_id`) with another user (`user_id`), in that direction only: `read` views, `write` also logs readings for the owner. Other modules use `canViewPatient` / `canWritePatient` from `accounts/index.ts`.

### 2. `readings` (`api/src/modules/readings/schema.ts`)

| Table | Purpose | Key Columns |
| --- | --- | --- |
| `custom_fields` | Built-in measures (`systolic`, `diastolic`, `pulse`, `glucose`) + admin fields | `id` (PK), `name_en`, `name_km`, `unit`, `decimals`, `min_value`, `max_value`, `normal_min`, `normal_max`, `built_in`, `active`, `created_at`, `updated_at` |
| `readings` | One measurement event (morning reading) | `id` (PK), `patient_id`, `entered_by`, `measured_at`, `method`, `note`, `photo_uri`, `photo_status`, `created_at`, `updated_at`, `deleted_at` |
| `reading_values` | Flexible key/value numbers per reading | `(reading_id, field_key)` composite PK, `reading_id`, `field_key`, `value` |
| `reminders` | Per-patient morning reminder time (US-17) | `patient_id` (PK), `enabled`, `minutes_after_midnight`, `updated_at` |

### 3. `ocr` & `reports`

- **`ocr`**: No tables (processes device photos and returns pre-filled values).
- **`reports`**: No tables (computes `/summary` and `/series` on the fly from `readings.listReadings()`).

## Useful Commands

```zsh
# Recreate local PGlite database from scratch (migrations + startups + seeds)
pnpm --filter @ehealth/api db:reset

# Re-run seeds without deleting existing data (idempotent)
pnpm --filter @ehealth/api db:seed

# Generate a new PostgreSQL SQL migration after changing any schema.ts
pnpm --filter @ehealth/api db:generate
```
