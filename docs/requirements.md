# **E-Health Monitoring App — Requirements & User Stories**

Task T3 · Kong Vong · Nov 18, 2026 · @Rith

## **Overview**

The app lets a patient (or the caretaker) record one blood pressure and blood glucose reading each morning, by typing it or photographing the device screen. Doctors and family then follow the trend and the max, min and average in reports and a dashboard. Khmer is the default language; English is the second.

**Platforms:** mobile app (patients, caretakers, family), web app (doctors, admin), one REST API, SQLite database.

**In scope**

* Daily morning readings: systolic / diastolic BP (mmHg), pulse (bpm), blood glucose (mg/dL)  
* Manual entry and OCR entry from a photo of the device display  
* History, charts over time, max / min / average per period  
* Five roles with different access  
* Admin-defined extra fields (for example weight, temperature)  
* Khmer and English interface

**Out of scope** (for this semester)

* Bluetooth or direct device sync  
* Diagnosis or medical advice from the app  
* Payments, appointments, chat between users  
* Integration with hospital systems

  ## **Users and roles**

Access is per patient: a doctor, caretaker or family member sees only the patients linked to them, and the patient approves each link.

| Role | Main app | Record readings | View readings & reports | Edit / delete readings | Add notes | Manage links & users | Configure fields |
| :---- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Patient** | Mobile | Own | Own | Own | Yes | Approve own links | No |
| **Caretaker** | Mobile | Linked patients | Linked patients | Own entries | Yes | No | No |
| **Family member** | Mobile | No | Linked patients | No | No | No | No |
| **Doctor** | Web (+ mobile view) | No | Linked patients | No | Yes (clinical note) | No | No |
| **Admin** | Web | No | All (support only) | Yes | No | All users | Yes |

A caretaker exists because many patients are elderly and will not use the phone themselves; the caretaker records for them.

## **Functional requirements**

| ID | Area | Requirement |
| :---: | :---- | :---- |
| **FR-01** | Accounts | Users sign up and sign in with phone number or email and a password. |
| **FR-02** | Accounts | Each user has exactly one role; the admin can change it. |
| **FR-03** | Links | A patient can invite a doctor, caretaker or family member by code or phone number, and remove the link. |
| **FR-04** | Readings | A reading stores systolic, diastolic, pulse, glucose, date-time, who entered it, entry method (manual / OCR), and an optional note. |
| **FR-05** | Readings | One morning reading per patient per day is expected; a second entry the same morning asks to replace or keep both. |
| **FR-06** | Readings | Values outside safe input limits (e.g. systolic 50–260 mmHg, glucose 20–600 mg/dL) are rejected; values outside normal ranges are flagged. |
| **FR-07** | OCR | The user photographs the device screen; the app reads the numbers and shows them in an editable form before saving. |
| **FR-08** | OCR | If OCR fails or confidence is low, the app falls back to manual entry with the photo still visible. |
| **FR-09** | History | Readings are listed newest first, filterable by date range. |
| **FR-10** | Reports | For a chosen period (7 / 30 / 90 days or custom), show max, min and average of each measure. |
| **FR-11** | Reports | Show a line chart of each measure over time, with normal-range bands. |
| **FR-12** | Dashboard | The doctor's dashboard lists linked patients with latest reading, 7-day average, and a flag for out-of-range or missed days. |
| **FR-13** | Dashboard | The patient's home screen shows today's status, the latest reading and a 7-day trend. |
| **FR-14** | Reminders | The mobile app sends a morning reminder at a time the patient chooses. |
| **FR-15** | Custom fields | The admin can add a tracked field (name in Khmer and English, unit, number type, min / max); it appears in the entry form and reports. |
| **FR-16** | Language | Every screen, message, report and date is available in Khmer and English; Khmer is the default. |
| **FR-17** | Export | A report can be exported as PDF for a doctor visit. |

## **Non-functional requirements**

| ID | Area | Requirement |
| :---: | :---- | :---- |
| **NFR-01** | Language | Khmer is the default UI language; all text comes from translation files (no hard-coded strings). Khmer Unicode font (e.g. Noto Sans Khmer, Kantumruy Pro) renders correctly on Android, iOS and web. |
| **NFR-02** | Language | Numbers and dates can show in Khmer numerals (១២៣) or Arabic numerals; stored values are always plain numbers. |
| **NFR-03** | Privacy | Health data is visible only to the patient and linked users; every API call checks the role and the link. |
| **NFR-04** | Security | Passwords hashed (bcrypt); HTTPS only; token-based API auth (JWT) with expiry. |
| **NFR-05** | Usability | Recording a reading takes under 30 seconds and at most 3 taps after the photo; large text and buttons for elderly users. |
| **NFR-06** | OCR | OCR reads the main values correctly on at least 80 % of clear photos of the team's test devices. |
| **NFR-07** | Performance | Reports for 90 days load in under 2 seconds on a mid-range phone. |
| **NFR-08** | Data | SQLite on the server, with a daily backup file; schema allows new admin-defined fields without code changes. |
| **NFR-09** | Offline | The mobile app saves a reading offline and syncs when back online (Should, not Must). |
| **NFR-10** | Quality | Unit and API tests for calculations (max / min / average) and access rules; one end-to-end test per role. |

## **User stories**

20 stories, 76 story points: 14 Must (56 pts), 3 Should (8 pts), 3 Could (12 pts). Points are first estimates (Fibonacci scale) for the team to confirm in planning poker.

| ID | Epic | User story | Acceptance criteria | Priority | Points |
| :---: | :---- | :---- | :---- | :---: | :---: |
| **US-01** | Accounts | As a user, I want to sign up and sign in, so that my health data stays private. | Phone or email \+ password; errors shown in Khmer; session token expires after 7 days. | Must | 3 |
| **US-02** | Accounts | As an admin, I want to set each user's role, so that people see only what their role allows. | Admin lists users and changes a role; the change applies at next request. | Must | 2 |
| **US-03** | Accounts | As a patient, I want to link my doctor, caretaker or family member, so that they can follow my readings. | 6-digit invite code valid 24 h; patient sees and removes links; a removed user loses access at once. | Must | 5 |
| **US-04** | Readings | As a patient or caretaker, I want to type in this morning's BP and glucose, so that it is recorded. | Fields: systolic, diastolic, pulse, glucose; limits per FR-06; saved with time, author and method. | Must | 3 |
| **US-05** | Readings | As a patient, I want to correct or delete a wrong reading, so that my reports stay accurate. | Edit and delete own entries; delete asks to confirm. | Must | 2 |
| **US-06** | Readings | As a patient, I want to see my past readings, so that I can check what I recorded. | Newest first; filter by date range; out-of-range values marked. | Must | 2 |
| **US-07** | OCR | As a patient or caretaker, I want to photograph the BP monitor and have the numbers filled in, so that I don't type them. | Camera opens; systolic, diastolic, pulse pre-filled and editable; user confirms before saving; photo kept with the reading. | Must | 8 |
| **US-08** | OCR | As a patient, I want to photograph the glucose meter the same way. | Glucose value pre-filled and editable; unit detected or chosen. | Must | 5 |
| **US-09** | OCR | As a user, I want to finish by hand when the photo can't be read. | On failure or low confidence: message in Khmer, empty form, photo still visible. | Must | 2 |
| **US-10** | Reports | As a patient or doctor, I want max, min and average for a period, so that I see the overall picture. | Periods 7 / 30 / 90 days and custom; values per measure; correct on test data. | Must | 3 |
| **US-11** | Reports | As a patient or doctor, I want a chart of each measure over time, so that I see the trend. | Line chart per measure; normal-range band; tap a point to see the reading. | Must | 5 |
| **US-12** | Dashboard | As a doctor, I want a dashboard of my patients, so that I spot who needs attention. | One row per patient: latest reading, 7-day average, flags for out-of-range and missed days; sorted by flags. | Must | 5 |
| **US-13** | Dashboard | As a family member, I want a read-only view of my relative's readings and report. | Same report screens, no edit buttons. | Should | 2 |
| **US-14** | Dashboard | As a patient, I want a home screen with today's status, so that I know if I have recorded today. | Shows done / not done today, latest reading, 7-day mini trend. | Should | 3 |
| **US-15** | Language | As a user, I want the app in Khmer by default and switchable to English. | All screens in both languages; choice remembered; Khmer font renders on Android, iOS and web. | Must | 3 |
| **US-16** | Admin | As an admin, I want to add a new field to track (e.g. weight), so that the app grows without new code. | Name in Khmer and English, unit, min / max; appears in entry form, history and reports. | Must | 8 |
| **US-17** | Reminders | As a patient, I want a morning reminder, so that I don't forget. | Patient sets the time; notification in the chosen language; none once recorded that day. | Should | 3 |
| **US-18** | Export | As a patient, I want a PDF of my report, so that I can show it at a clinic visit. | PDF with period, table, max / min / average, chart; Khmer text renders. | Could | 5 |
| **US-19** | Notes | As a doctor, I want to add a note to a patient's report. | Note visible to the patient and caretaker, with date and author. | Could | 2 |
| **US-20** | Offline | As a patient, I want to record without internet and sync later. | Reading saved locally; synced automatically; no duplicates. | Could | 5 |

## **Who owns what**

Each developer owns one module from database to screen, so nobody waits for another person's code during a sprint. The only shared step is the contracts and skeleton in Design week (Dec 3 – 9), finished before Sprint 1 starts.

| Module | Owner | Stories (points) | Total | Owns in the code |
| :---- | :---- | :---- | :---: | :---- |
| **Accounts & doctor view** | Phayuk | US-01 (3), US-02 (2), US-03 (5), US-12 (5) | 15 | `api/accounts`, `web/accounts`, `web/doctor`, `mobile/accounts`; tables `users`, `links` |
| **Readings** | Seyla | US-04 (3), US-05 (2), US-06 (2), US-17 (3), US-16 (8) | 18 | `api/readings`, `api/fields`, `web/fields`, `mobile/readings`, `mobile/reminders`; tables `readings`, `reading_values`, `fields` |
| **OCR** | Phak | OCR spike (3), US-08 (5), US-07 (8), US-09 (2) | 18 | `mobile/ocr` (and `api/ocr` if OCR runs on the server); no tables |
| **Reports & platform** | Rith | US-15 (3), US-10 (3), US-11 (5), US-14 (3), US-13 (2) | 16 | `api/reports`, `web/reports`, `mobile/reports`, `mobile/home`; shared app shells, language files set-up, dev login, seed data |

Stretch stories stay in the owner's module: US-19 doctor notes (Phayuk), US-20 offline entry (Seyla), US-18 PDF export (Rith). Rith has fewer points because of sprint planning (T11), the skeleton and CI tests (T17).

### **Rules that keep everyone independent**

1. **Contracts first (Dec 3 – 9).** Each owner writes their module's endpoints in `docs/api.yaml` (OpenAPI) and their tables in `docs/schema.md`. They are frozen at "Design reviewed" (Dec 9). After that, an owner may only add fields or endpoints, never rename or remove them.  
2. **Skeleton before Sprint 1 (Rith, Dec 3 – 9).** API, web and mobile app shells; Khmer / English files set up; a dev login with one test user per role, so nobody waits for real sign-in; a seed script with 4 test patients and 90 days of readings; a mock server generated from `api.yaml`, so screens work before the real endpoint exists.  
3. **Stay in your own folders.** Each module has its own folders, its own database migration files and its own language files (`locales/km/<module>.json`, `locales/en/<module>.json`). Shared files (routes, menu, database connection, package files) change only in small pull requests that Rith merges.  
4. **Fixed hand-overs between modules,** agreed in Design week:  
   * OCR → Readings: the OCR screen opens the reading form with `{systolic, diastolic, pulse, glucose, photo}` as starting values.  
   * Access: every endpoint calls `canView(user, patient)` from day 1\. Phayuk owns it; until it is real, the dev version allows everything.  
   * Doctor dashboard → Reports: `GET /patients/{id}/summary` from Rith; Phayuk uses the mock until it is ready.  
   * Custom fields: the `reading_values` table is in the schema from the start, so US-16 does not break reports.  
5. **Git.** One branch per story; any one teammate reviews a pull request within 24 hours; merge when tests pass; `main` always runs. Each owner writes the tests for their own module.

   ## **Sprint mapping**

Each developer works only on their own module in every sprint; sprints hold 23, 24 and 20 points. The 3 Could stories are stretch work inside each owner's module.

* **Design week (Dec 3 – 9):** contracts (`api.yaml`, `schema.md`) by all; skeleton, dev login, seed data and mock server by Rith.  
* **Sprint 1 (Dec 10 – 23), goal:** sign in, record a reading by hand, in Khmer; glucose read by photo. 23 pts.  
* **Sprint 2 (Dec 24 – Jan 11), goal for the midterm demo:** BP read by photo, patient links, reminders, max / min / average and chart. 24 pts.  
* **Sprint 3 (Jan 12 – 25), goal:** doctor dashboard, patient home, family view, admin custom fields. Feature-complete by the Jan 25 site deadline. 20 pts.

| Sprint | Phayuk — Accounts | Seyla — Readings | Phak — OCR | Rith — Reports & platform |
| :---: | :---- | :---- | :---- | :---- |
| **1** | US-01 Sign in (3), US-02 Roles (2) — 5 pts | US-04 Enter by hand (3), US-05 Edit / delete (2), US-06 History (2) — 7 pts | OCR spike (3), US-08 Glucose meter (5) — 8 pts | US-15 Khmer / English (3) — 3 pts |
| **2** | US-03 Patient links (5) — 5 pts | US-17 Morning reminder (3) — 3 pts | US-07 BP monitor (8) — 8 pts | US-10 Max / min / avg (3), US-11 Chart (5) — 8 pts |
| **3** | US-12 Doctor dashboard (5) — 5 pts | US-16 Admin custom fields (8) — 8 pts | US-09 Fallback (2) \+ accuracy on more devices, acceptance test cases — 2 pts | US-14 Patient home (3), US-13 Family view (2) — 5 pts |
| **Stretch** | US-19 Doctor notes (2) | US-20 Offline entry (5) | — | US-18 PDF export (5) |

  ## **Proposed changes to the gicitc.com plan**

Rename the generic tasks to each owner's module work, add 9 tasks so every developer has their own task in each sprint, and move the demo deployment before the Jan 25 site deadline.

| Ref | Now | Change to | Owner |
| :---: | :---- | :---- | :---- |
| **T6** | Architecture and data model | Contracts: `api.yaml` \+ `schema.md` (each writes own module; Phayuk merges) | Phayuk |
| **new, Design** | — | Skeleton, dev login, seed data, mock server (Dec 3 – 9\) | Rith |
| **T12** | Sign-in and user roles | Accounts: sign-in and roles (US-01–02) | Phayuk |
| **T13** | Main data: create, list, edit, delete | Readings: record, edit, list (US-04–06) | Seyla |
| **new, Sprint 1** | — | OCR spike \+ glucose meter OCR (US-08) | Phak |
| **new, Sprint 1** | — | Khmer / English set-up (US-15) | Rith |
| **T16** | Core use cases | OCR for BP monitor (US-07) | Phak |
| **new, Sprint 2** | — | Patient links (US-03) | Phayuk |
| **new, Sprint 2** | — | Morning reminder (US-17) | Seyla |
| **new, Sprint 2** | — | Reports: max / min / average, chart (US-10–11) | Rith |
| **T17** | Unit and integration tests | CI set-up and cross-module tests (each owner tests own module) | Rith |
| **T20** | Remaining use cases | Admin custom fields (US-16) | Seyla (was Phayuk) |
| **T21** | Search, reports and polish | Doctor dashboard (US-12) | Phayuk (was Seyla) |
| **new, Sprint 3** | — | OCR fallback and accuracy (US-09) | Phak |
| **new, Sprint 3** | — | Patient home and family view (US-14, US-13) | Rith |
| **T25** | Deployment of the demo, Jan 26 – Feb 1 | Move into Sprint 3, done by Jan 22 | Rith |

Also:

* Put the repository link in the Code field on the team page now; add the Demo link when T25 is done (before Jan 25, 11:59 PM).  
* Enter the 20 stories in a planning-poker room and import them into the backlog with the agreed points.  
* Save the baseline on the Timeline tab once the changes are in, before the proposal milestone (T4, Dec 2).

  ## **Open questions**

* Which BP monitor and glucose meter models will we test OCR on? We need at least one of each by Dec 10\.  
* OCR on the phone (e.g. Google ML Kit) or on the server (e.g. Tesseract)? Decided by the spike in Sprint 1\.  
* Glucose unit: mg/dL only, or also mmol/L?  
* Normal ranges for flags: which reference do we cite (e.g. WHO / Cambodian Ministry of Health), and can a doctor adjust them per patient?  
* Mobile framework (Flutter or React Native) and web framework: Phayuk to confirm in T6 architecture.  
* Lecturer: is a server-side SQLite database acceptable for the demo, or should the mobile app also keep a local SQLite copy?  
* Lecturer: does the Jan 25 edit deadline also freeze the code repository, or only the links on the team page?  
* Is real patient data allowed in the demo, or only made-up test data?  
  