# Accounts module

Owner: Phayuk. Users, sign-in, roles, patient links, invite codes and doctor notes (US-01, US-02, US-03, US-12).

## Files

| File                                         | What                                                                           |
| -------------------------------------------- | ------------------------------------------------------------------------------ |
| `schema.ts`                                  | Tables: `users`, `patient_links`, `invite_codes`, `doctor_notes`               |
| `routes.ts`                                  | All `/auth/*` routes below                                                     |
| `codes.ts`                                   | 6-digit email codes: issue, check, lock (used by verify email and reset)       |
| `mail.ts`                                    | `sendMail`: console in dev (`MAIL_ENABLED=false`), Resend when true            |
| `mail-templates.ts`                          | Khmer + English email texts                                                    |
| `email-verification.ts`, `password-reset.ts` | Issue a code and email it                                                      |
| `password.ts`                                | scrypt hashing (`hashPassword`, `verifyPassword`), format `scrypt$salt$hash`   |
| `rate-limit.ts`                              | Small per-IP limiter used on the public auth routes                            |
| `seed.ts`                                    | Demo users, links, invite code and notes. Safe to run twice. Password `123456` |
| `index.ts`                                   | Public API of the module and the access rule (`registerAccessChecker`)         |

## Auth routes

| Route                             | Auth | Limit    | What                                                                 |
| --------------------------------- | ---- | -------- | -------------------------------------------------------------------- |
| `POST /auth/register`             | none | 5 / min  | Create an account, returns `{ token, user }`. Always a `user`        |
| `POST /auth/login`                | none | 10 / min | Email or phone plus password, returns `{ token, user }`              |
| `GET /auth/me`                    | JWT  |          | The signed-in user                                                   |
| `POST /auth/verify-email/send`    | JWT  | 5 / min  | Email a new verification code (register sends the first one)         |
| `POST /auth/verify-email/confirm` | JWT  | 10 / min | `{ code }`, marks the email verified, returns the user               |
| `POST /auth/password/forgot`      | none | 5 / min  | `{ email }`, always `204`, emails a reset code if the account exists |
| `POST /auth/password/reset`       | none | 10 / min | `{ email, code, newPassword }`, `204`, then sign in again            |
| `POST /auth/password/change`      | JWT  | 10 / min | `{ currentPassword, newPassword }`, `204`                            |

- Tokens come only from `signToken()`.
- Email is required and stored in lowercase. Phone is optional; spaces and dashes are ignored when comparing.
- A wrong password and an unknown user both give `401 invalid_credentials`.
- `register` has a hidden `website` field (honeypot). Anything in it is a `400`.
- The limiter counts per IP in memory. Behind a proxy, set `trust proxy` in `app.ts`, or every user shares one IP.

## Email codes

- 6 digits, valid 15 minutes, work once, locked after 5 wrong tries. A new code replaces the old one, one per minute.
- Only an HMAC of the code is stored (table `auth_codes`). Verify and reset codes are separate.
- `MAIL_ENABLED=false` (default): nothing is sent, the email is printed in the API console, so copy the code from there.
- `MAIL_ENABLED=true`: sent with Resend. `RESEND_API_KEY` and `MAIL_FROM` are then required, or the API will not start.
- `forgot` never says whether the email exists. A good reset also marks the email as verified.
- Tokens are not revoked on a password change or reset; they expire after 7 days.
- Demo users (phone only, no email) cannot use verify or reset.

Error keys the apps must translate: `errors.invalid_credentials`, `errors.email_taken`, `errors.phone_taken`, `errors.too_many_requests`, `errors.invalid_code`, `errors.code_cooldown`, `errors.already_verified`, `errors.no_email`, `errors.mail_failed`, `errors.invalid_password`.

## Roles and sharing

- Two account roles: `user` and `admin`.
- Who may see or log someone's data comes from `patient_links`, not from the role. `permission` is `read` or `write`.
- Other modules use `canViewPatient` / `canWritePatient` from `index.ts` (or `requirePatientAccess` for viewing).

## Admin

- Make an admin: `pnpm --filter @ehealth/api admin:create you@example.com "Your Name"` (stop `pnpm dev` first with the embedded database). There is no API for it.
- `GET /admin/users`, `PATCH /admin/users/:id { suspended }`, `GET /admin/users/:id/links`, `DELETE /admin/users/:id/links/:linkId`.
- Suspension is checked on every signed-in request, through `registerAccountCheck` in `shared/auth.ts`.
- New error keys for the apps: `errors.account_suspended`, `errors.cannot_suspend_admin`.

## Sharing (QR)

| Route                                            | Who          | What                                                                                  |
| ------------------------------------------------ | ------------ | ------------------------------------------------------------------------------------- |
| `POST /sharing/codes { kind }`                   | owner        | `code`: 6 digits, 10 minutes (the apps draw the QR). `link`: token, 24 hours. One use |
| `POST /sharing/requests { code }`                | other person | Pending request, no access yet                                                        |
| `POST /sharing/links/:id/approve { permission }` | owner        | Active, `read` by default                                                             |
| `PATCH /sharing/links/:id { permission }`        | owner        | Switch `read` / `write`                                                               |
| `DELETE /sharing/links/:id`                      | either       | Decline, revoke or leave                                                              |
| `GET /sharing`                                   | anyone       | `sharedByMe` and `sharedWithMe`                                                       |

New error keys for the apps: `errors.own_code`, `errors.already_linked` (and `errors.invalid_code`).

## Doctors

- Roles: `user`, `doctor`, `admin`. Anyone registers as a `user`; admins come only from the command.
- To become a doctor: `POST /doctor-applications?licenseNo=...` with the licence photo or PDF as the body (5 MB, type checked by its first bytes). An admin approves or rejects with a reason.
- The file goes to the document store (`documents.ts`): `STORAGE_DRIVER=local` is a private folder, `s3` is a private bucket (`S3_BUCKET`, `AWS_REGION`, optional `S3_ENDPOINT` for MinIO). The database only keeps the key.
- `requireAuth` takes the role from the database on every request, so approving or revoking applies at once.
- New error keys: `errors.unsupported_document`, `errors.application_pending`, `errors.already_doctor`, `errors.already_reviewed`.

## Overview

`GET /overview` is "who can I see": me and everyone who shares with me, each with their newest reading, 7-day averages and flags (`needsAttention`, `recordedToday`, `missedDays7`, `outOfRange7`). The phone's Home and a doctor's patient list both use it. Code: `overview.ts`. The attention rule: the newest reading is out of the normal range, or 3 or more readings in 7 days are, or 2 or more days in 7 were missed.
