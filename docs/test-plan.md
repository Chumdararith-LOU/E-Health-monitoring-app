# Test plan (T75)

**Owner:** SOPHEAP SOTHIPHAK · **Dates:** 2026-12-03 to 2026-12-07 · **Milestone:** Design reviewed 2026-12-09
**GitHub:** [#18](https://github.com/Chumdararith-LOU/E-Health-monitoring-app/issues/18) · sub [#58](https://github.com/Chumdararith-LOU/E-Health-monitoring-app/issues/58) (acceptance tests) · [#59](https://github.com/Chumdararith-LOU/E-Health-monitoring-app/issues/59) (OCR benchmark)

Two parts:

- **A. Acceptance tests** for the five roles (#58): 73 test cases written from the teacher's requirements and user stories, covering all 20 stories.
- **B. OCR benchmark** (#59): how we measure whether OCR reads the BP monitor and the glucose meter well enough (US-07, US-08, US-09).

---

## A. Acceptance tests per role (#58)

Every row comes from [`docs/requirements.md`](requirements.md): the acceptance criteria of a user story (US), a functional or non-functional requirement (FR / NFR), or the access table under "Users and roles" (shown as **Roles**). Nothing is added that is not in that document. Where the document leaves a value open, the row says so instead of inventing one.

### A1. How to run

- **Data:** `pnpm --filter @ehealth/api db:seed` (safe to run twice). Every demo user's password is `123456`.
- **Mobile** (patient, caretaker, family): `mobile/README.md` → `setup.bat` / `flutter run`.
- **Web** (doctor, admin): `pnpm --filter @ehealth/web dev`.
- **API checks** (rows marked *API*): use the Bruno collection in `api/requests/ehealth-api/`, signed in as the user in the row. "403" means the API refuses; the screen must also hide the action.
- **Pass?** column: `✅` with the date, or `❌` with the issue number. A row can only be run once its story is built (see the Sprint column).

| Account | Role | Sign in with | Linked to |
|---|---|---|---|
| Sok Chantha (p1) | Patient | `012 345 678` | Doctor d1 (active), doctor d2 (pending), family f1 |
| Keo Sreymom (p2) | Patient | `017 222 310` | Doctor d1, caretaker c1 |
| Chea Vuthy (p3) | Patient | `015 880 112` | Doctor d1 only (used as the "not linked" patient) |
| Meas Sophea (p4) | Patient | `010 456 901` | Doctor d1, caretaker c1 |
| Dara Pich (c1) | Caretaker | `011 765 432` | p2, p4 |
| Sok Sreyleak (f1) | Family | `096 555 0101` | p1 |
| Dr. Lim Bunthoeun (d1) | Doctor | `023 900 100` | p1–p8 |
| Dr. Ouk Malis (d2) | Doctor | `023 900 200` | p1 (pending, not approved) |
| System Admin (a1) | Admin | `admin@ehealth.kh` | all (support) |

Seed invite code: `246810` (patient p1, relation family, valid 24 h from seeding).

### A2. Patient (mobile)

| ID | Source | Steps | Expected result | Sprint | Pass? |
|---|---|---|---|---|---|
| AT-P-01 | US-01, FR-01 | Sign in as p1 with phone number and password. | Signed in; home screen opens in Khmer. | 1 | |
| AT-P-02 | US-01 | Sign in as p1 with a wrong password. | Not signed in; error shown in Khmer. | 1 | |
| AT-P-03 | US-01, FR-01 | Sign up a new patient with an email and a password; sign out; sign in again with the email. | Account created; sign-in works with the email. | 1 | |
| AT-P-04 | US-01, NFR-04 | *API:* sign in, decode the returned token. Then call `whoami` with a token whose expiry has passed. | Token expiry is 7 days after issue; the expired token gets 401. | 1 | |
| AT-P-05 | US-04, FR-04 | Record by hand: systolic 128, diastolic 82, pulse 72, glucose 110. Save. | Saved. History shows the reading with date-time, author = Sok Chantha, method = manual. | 1 | |
| AT-P-06 | US-04, FR-06 | Try to save systolic 261, then 49; glucose 601, then 19. | Each is rejected and not saved; the field shows an error. | 1 | |
| AT-P-07 | US-04, FR-06 | Save systolic 260 and 50 (separate readings); glucose 600 and 20. | All four boundary values are accepted. | 1 | |
| AT-P-08 | FR-06, US-06 | Save a reading that is inside the safe limits but outside the normal range. | Saved, and flagged as out of range in history. *Normal ranges are an open question in the requirements; use the values the team fixes in the design review (D, "Normal-range medical reference").* | 1 | |
| AT-P-09 | FR-05 | Save a morning reading, then save a second one the same morning. Repeat twice: choose "replace", then "keep both". | The app asks to replace or keep both. Replace → one reading for the morning; keep both → two. | 1 | |
| AT-P-10 | FR-04, Roles | Add a note to a reading and save. | The note is saved and shown with the reading. | 1 | |
| AT-P-11 | US-05 | Edit one of p1's own readings (change systolic). | The new value shows in history and in the report. | 1 | |
| AT-P-12 | US-05 | Delete a reading. First cancel at the confirm step, then confirm. | Delete asks for confirmation. Cancel keeps the reading; confirm removes it from history and the report. | 1 | |
| AT-P-13 | US-06, FR-09 | Open history; filter to a 7-day date range. | Newest first; only readings in the range; out-of-range values are marked. | 1 | |
| AT-P-14 | US-08, FR-07 | Photograph the glucose meter. | Camera opens; glucose value pre-filled and editable; unit detected or chosen; saved only after the user confirms; method = OCR. | 1 | |
| AT-P-15 | US-07, FR-07 | Photograph the BP monitor. | Systolic, diastolic and pulse pre-filled and editable; user confirms before saving; the photo is kept with the reading. | 2 | |
| AT-P-16 | US-09, FR-08 | Photograph something that cannot be read (blurred screen, or a blank wall). | Message in Khmer; empty form; the photo is still visible; the user can finish by hand and save. | 3 | |
| AT-P-17 | NFR-05 | Time AT-P-14 with a stopwatch from the photo to "saved"; count taps after the photo. | Under 30 seconds; at most 3 taps after the photo. | 1 | |
| AT-P-18 | US-10, FR-10 | Open the report for 7, 30, 90 days and a custom range. Compare max / min / average of each measure with a hand calculation on the same seeded readings. | Values match the hand calculation for every period and measure. | 2 | |
| AT-P-19 | US-11, FR-11 | Open the chart of each measure; tap a point. | One line chart per measure with a normal-range band; tapping a point shows that reading. | 2 | |
| AT-P-20 | NFR-07 | Open the 90-day report on a mid-range Android phone. | Loads in under 2 seconds. | 2 | |
| AT-P-21 | US-14, FR-13 | Open home before recording today, then record and go back home. | Before: "not done today". After: "done", the latest reading and the 7-day mini trend. | 3 | |
| AT-P-22 | US-03, FR-03 | Create an invite code for a family member. | A 6-digit code is shown. It works within 24 h and is refused after 24 h. | 2 | |
| AT-P-23 | Roles, US-03 | Doctor d2 has a pending link to p1. As p1, approve it; then sign in as d2. | Before approval d2 cannot see p1; after approval d2 sees p1. | 2 | |
| AT-P-24 | US-03, FR-03 | As p1, open links and remove family f1. Then, as f1, refresh p1's readings. | p1 sees the list of links. f1 loses access at once (the next request gets 403). | 2 | |
| AT-P-25 | US-15, FR-16, NFR-01 | Switch to English; go through every screen; close and reopen the app; switch back to Khmer. Repeat on Android and iOS. | Every screen in both languages; the choice is remembered after restart; Khmer font renders correctly. | 1 | |
| AT-P-26 | NFR-02 | Show numbers in Khmer numerals; *API:* read the same reading. | Screen shows ១២៨; the API returns the plain number 128. | 1 | |
| AT-P-27 | US-17, FR-14 | Set the reminder time to 2 minutes from now. Then record a reading and wait for the next day's reminder time. | Notification arrives in the chosen language; no reminder once the day's reading is recorded. *(Should)* | 2 | |
| AT-P-28 | NFR-03 | *API:* as p1, request p3's readings and report. | 403. | 1 | |
| AT-P-29 | Roles | *API:* as p1, call the admin fields and user-role endpoints. | 403 (patients cannot configure fields or manage users). | 1 | |
| AT-P-30 | US-18, FR-17 | Export the 30-day report as PDF. | PDF has period, table, max / min / average and chart; Khmer text renders. *(Could, stretch)* | 3 | |
| AT-P-31 | US-20, NFR-09 | Turn on airplane mode; record a reading; turn the network back on. | Saved locally, synced automatically, no duplicate. *(Could, stretch)* | 3 | |
| **AT-P-E2E** | NFR-10 | Sign in → photograph the glucose meter → confirm → home → 7-day report. | Home shows "done today"; the new reading is in history and in the report's max / min / average. | 3 | |

### A3. Caretaker (mobile)

| ID | Source | Steps | Expected result | Sprint | Pass? |
|---|---|---|---|---|---|
| AT-C-01 | US-01, Roles | Sign in as c1. | Signed in; sees only patients p2 and p4. | 1 | |
| AT-C-02 | US-04, FR-04 | For p2, record a reading by hand. | Saved under p2 with author = Dara Pich (caretaker), method = manual. | 1 | |
| AT-C-03 | US-07, US-08 | For p4, record by photo (BP monitor and glucose meter). | Values pre-filled and editable; saved under p4 with author = caretaker, method = OCR. | 2 | |
| AT-C-04 | Roles, US-10, US-11 | Open p2's history and reports. | History, max / min / average and charts are shown for p2. | 2 | |
| AT-C-05 | Roles | Edit, then delete, the reading c1 made in AT-C-02. | Both allowed (own entry); delete asks to confirm. | 1 | |
| AT-C-06 | Roles | Try to edit and delete a reading that p2 entered. *API:* send the same edit and delete. | No edit / delete button; the API returns 403. | 1 | |
| AT-C-07 | Roles | Add a note to a reading for p2. | Note saved with the reading. | 1 | |
| AT-C-08 | NFR-03 | *API:* request p3's readings; try to record a reading for p3. | 403 for both; p3 is not in c1's list. | 1 | |
| AT-C-09 | Roles | *API:* call the link-management, user-role and admin fields endpoints. | 403 for each. | 2 | |
| AT-C-10 | US-03 | As p2, remove the link to c1; then, as c1, refresh. | c1 loses access to p2 at once; p4 is still visible. | 2 | |
| AT-C-11 | US-19 | After doctor d1 adds a note to p2's report (AT-D-07), open p2's report as c1. | The note is visible with date and author. *(Could, stretch)* | 3 | |
| **AT-C-E2E** | NFR-10 | Sign in → choose p4 → record by hand → open p4's history. | Reading is at the top, marked as entered by the caretaker. | 3 | |

### A4. Family member (mobile)

| ID | Source | Steps | Expected result | Sprint | Pass? |
|---|---|---|---|---|---|
| AT-F-01 | US-01, Roles | Sign in as f1. | Signed in; sees only p1. | 1 | |
| AT-F-02 | US-13 | Open p1's history and report screens. | Same screens as the patient's; no edit or delete buttons. *(Should)* | 3 | |
| AT-F-03 | Roles | Look for a way to record. *API:* create a reading for p1. | No record option; the API returns 403. | 1 | |
| AT-F-04 | Roles | *API:* edit and delete one of p1's readings. | 403 for both. | 1 | |
| AT-F-05 | Roles | Try to add a note. *API:* send a note. | No note option; the API returns 403. | 1 | |
| AT-F-06 | NFR-03 | *API:* request p2's readings. | 403. | 1 | |
| AT-F-07 | US-03, FR-03 | Sign up a new family user; enter invite code `246810`; as p1, approve the link; back as the new user, open p1. | The link appears for p1 to approve; after approval the new user sees p1 read-only. | 2 | |
| **AT-F-E2E** | NFR-10 | Sign in → open p1 → 30-day report → tap a chart point. | Report and chart shown; the tapped reading opens; no edit option anywhere. | 3 | |

### A5. Doctor (web)

| ID | Source | Steps | Expected result | Sprint | Pass? |
|---|---|---|---|---|---|
| AT-D-01 | US-01 | Sign in on web as d1. | Signed in; dashboard opens in Khmer. | 1 | |
| AT-D-02 | US-12, FR-12 | Open the dashboard. | One row per linked patient (8): latest reading, 7-day average, flags for out-of-range and missed days; sorted by flags. | 3 | |
| AT-D-03 | US-12 | Pick one patient and compare the dashboard's 7-day average with a hand calculation. | Values match. | 3 | |
| AT-D-04 | Roles | Sign in as d2 (link to p1 still pending). | p1 is not on d2's dashboard and cannot be opened. | 2 | |
| AT-D-05 | US-10, US-11 | Open p1; view max / min / average for 7 / 30 / 90 days and custom, and the charts. | Same values as the patient sees in AT-P-18; charts with normal-range band. | 2 | |
| AT-D-06 | Roles | Look for record / edit / delete on p1's readings. *API:* create, edit and delete a reading for p1. | No such buttons; the API returns 403 for all three. | 1 | |
| AT-D-07 | US-19, Roles | Add a clinical note to p2's report. Then open it as p2 and as caretaker c1. | Note visible to the patient and caretaker with date and author d1. *(Could, stretch)* | 3 | |
| AT-D-08 | NFR-03 | *API:* as d2, request p1's readings. | 403 until p1 approves the link. | 2 | |
| AT-D-09 | US-15 | Switch the web app to English and back; reload the page. | All screens in both languages; choice remembered; Khmer font renders. | 1 | |
| AT-D-10 | US-18 | On a patient page, export the report as PDF. | PDF with period, table, max / min / average and chart; Khmer renders. *(Could, stretch)* | 3 | |
| **AT-D-E2E** | NFR-10 | Sign in → dashboard → open the top flagged patient → 30-day report. | The flagged patient has an out-of-range or missed-day flag that matches the readings in the report. | 3 | |

### A6. Admin (web)

| ID | Source | Steps | Expected result | Sprint | Pass? |
|---|---|---|---|---|---|
| AT-A-01 | US-01 | Sign in on web with `admin@ehealth.kh`. | Signed in. | 1 | |
| AT-A-02 | US-02, FR-02 | List users; change f1's role from family to caretaker. Without signing f1 out, make f1's next API call. | The list shows every user with exactly one role; f1's next request is handled with the new role. | 1 | |
| AT-A-03 | US-16, FR-15 | Add a field: Khmer and English name, unit, number type, min and max (for example weight, kg, 20–250). | The field appears in the mobile entry form, in history and in reports. | 3 | |
| AT-A-04 | FR-15, NFR-08 | Record a value outside the new field's min / max; then a value inside. | Outside is rejected; inside is saved and shown in reports. No code change or redeploy was needed. | 3 | |
| AT-A-05 | Roles | Open readings for any patient (for example p3). | All patients' readings are visible (support). | 1 | |
| AT-A-06 | Roles | Edit one reading of p3, then delete one (confirm). | Both work; history and report update. | 1 | |
| AT-A-07 | Roles | Remove a link between a patient and a linked user. | The link is removed; that user loses access at once. | 2 | |
| AT-A-08 | Roles | Look for "record reading" and "add note". *API:* try both. | Not offered; the API returns 403. | 1 | |
| AT-A-09 | Roles | *API:* as d1 (not admin), call the user-role and fields endpoints. | 403. | 1 | |
| **AT-A-E2E** | NFR-10 | Sign in → add a tracked field → sign in on mobile as p1 → record a value in it → open p1's report. | The new field is in the form and its value appears in the report. | 3 | |

### A7. Coverage

| Story | Test cases |
|---|---|
| US-01 | AT-P-01–04, AT-C-01, AT-F-01, AT-D-01, AT-A-01 |
| US-02 | AT-A-02 |
| US-03 | AT-P-22–24, AT-C-10, AT-F-07, AT-A-07 |
| US-04 | AT-P-05–08, AT-C-02 |
| US-05 | AT-P-11–12, AT-C-05 |
| US-06 | AT-P-13 |
| US-07 | AT-P-15, AT-C-03 |
| US-08 | AT-P-14, AT-C-03 |
| US-09 | AT-P-16 |
| US-10 | AT-P-18, AT-C-04, AT-D-05 |
| US-11 | AT-P-19, AT-C-04, AT-D-05 |
| US-12 | AT-D-02–03 |
| US-13 | AT-F-02 |
| US-14 | AT-P-21 |
| US-15 | AT-P-25, AT-D-09 |
| US-16 | AT-A-03–04 |
| US-17 | AT-P-27 |
| US-18 | AT-P-30, AT-D-10 |
| US-19 | AT-C-11, AT-D-07 |
| US-20 | AT-P-31 |
| NFR-02 / 03 / 04 / 05 / 07 | AT-P-26 / AT-P-28, AT-C-08, AT-F-06, AT-D-08 / AT-P-04 / AT-P-17 / AT-P-20 |
| NFR-06 | Part B |
| NFR-10 (one end-to-end test per role) | AT-P-E2E, AT-C-E2E, AT-F-E2E, AT-D-E2E, AT-A-E2E |

All 20 user stories have at least one test case. The results are filled in during "Acceptance tests and bug fixes" (Jan 26 – Feb 8); rows can be run earlier, at the end of the sprint that builds the story.

### A8. Open points (from "Open questions" in the requirements)

1. **Normal ranges** for the out-of-range flag are not fixed yet (AT-P-08, AT-P-13, AT-P-19, AT-D-02). The rows use whatever reference the team agrees.
2. **Glucose unit**: mg/dL only, or also mmol/L (AT-P-14). If mmol/L is added, AT-P-06/07 also need the mmol/L limits.
3. **Real patient data** is not used in any test; all rows run on seeded demo data.

---

## B. OCR benchmark (#59)

### B1. Goal

Decide, with numbers, which OCR engine the app uses for the BP monitor and the glucose meter, and whether it meets the target. This is the OCR spike (issue #23, Sprint 1) and the base for US-07, US-08 and US-09.

### B2. Pass rules

The scorer is `tools/ocr-bench` (see its README). Targets are already in `ocrbench/score.py`.

| Measure | Meaning | Target |
|---|---|---|
| Field accuracy | correct fields / all fields. BP: systolic, diastolic, pulse. Glucose: value and unit | **≥ 80% per device** |
| Silent errors | wrong value shown **without** a "please check" flag | **≤ 5% of fields** |
| Reading accuracy | photos with every field correct | report only |
| Fallback | photos sent to manual entry (US-09) | report only |

A photo sent to manual entry counts as "not read": wrong, but never silent, because the user types the values while seeing the photo. A silent error is the dangerous case, so it has its own limit.

**Sample size note.** 20 photos is enough to show an engine *fails*, not to prove it *passes*. Exact 95% confidence intervals (Clopper–Pearson) for readings out of 20:

| Correct / 20 | Score | 95% interval |
|---|---|---|
| 14 | 70% | 46–88% |
| 16 | 80% | 56–94% |
| 18 | 90% | 68–99% |
| 20 | 100% | 83–100% |

So:

- Every result is reported as **score with its 95% interval**, not only the score.
- An engine **fails** if its upper bound is below 80%. It **passes clearly** only if its lower bound is above 80%.
- If the interval contains 80% and the decision matters (for example the two engines are close), take **30 more photos per device (50 in total)** and score again. At 50 photos, 40/50 gives 66–90% and 45/50 gives 78–97%.

### B3. What we compare

| Engine name in report | What it is | How it runs |
|---|---|---|
| `mlkit` | Google ML Kit text recognition, on the phone | the app writes a token file, then `bench.py from-tokens` |
| `tesseract` | Tesseract, English model, no pre-processing | `bench.py run-tesseract` |
| `tesseract-gray` / `tesseract-bw` | Tesseract with `--prep gray` or `--prep bw` | same, with `--prep` |
| `tesseract-ssd` / `tesseract-7seg` | Tesseract with the seven-segment models from [tessdata_ssd](https://github.com/Shreeshrii/tessdata_ssd) | same, with `--lang ssd` or `--lang 7seg` |

Expectations from published work, so the team is not surprised:

- Plain Tesseract and cloud OCR did badly on home BP screens. On 8,192 Omron photos, Tesseract read 20% (SBP) of good photos and Google Cloud Vision 42%, while a trained CNN read 91% ([Kulkarni et al. 2021](https://www.frontiersin.org/journals/artificial-intelligence/articles/10.3389/frai.2021.543176/full)). On pulse oximeters, Tesseract read 0% ([PACMAN, Boonnag et al.](https://arxiv.org/pdf/2212.04964)).
- The Oxford method read 93% of single digits but only about half of the full readings ([Finnegan et al. 2019](https://eng.ox.ac.uk/lcmt/resources/resources-seven-segment)).
- No published result for ML Kit on these screens was found, so this benchmark is new evidence.

### B4. Photos

**Main set: our own photos, 20 per device.** Taken with the team's test devices (needed by Dec 10).

| Condition (write exactly this in `condition`) | BP | Glucose |
|---|---|---|
| `bright straight` (room light, phone parallel to screen) | 4 | 4 |
| `bright tilted` (about 30°) | 3 | 3 |
| `dim straight` (one lamp, evening) | 3 | 3 |
| `dim tilted` | 3 | 3 |
| `daylight window` | 3 | 3 |
| `glare` (light reflected on the screen) | 2 | 2 |
| `hard` (45° tilt, or far away so the screen is small) | 2 | 2 |
| **Total** | **20** | **20** |

Rules:

1. **Different readings.** Each photo shows a different reading. Cover high, normal and low values, a 2-digit pulse, a systolic of 100 or more, and (glucose) a value with a decimal point if the meter shows mmol/L. Repeat measurements or use the device memory to get variety.
2. **At least two phones**, one of them a low-cost Android, because patients will use such phones.
3. **Normal phone camera**, default settings, no zoom, no edits. Do not throw away bad photos: they are part of the test.
4. **Write the true reading first.** Fill the truth row from the device screen *before* running any OCR. A second team member checks every truth row against the photo.
5. **File names:** `bp_01.jpg` … `bp_20.jpg`, `glu_01.jpg` … `glu_20.jpg`. Note the phone model in the `condition` only if the team decides to compare phones; otherwise keep the condition names above.
6. **Privacy:** photos show only the device screen, no faces, names or hands with rings.

**Extra set: public photos (other brands).** To check that the result does not depend on our one device:

- 20 BP photos from Roboflow [screen-ak6g3](https://universe.roboflow.com/sphygmomanometer/screen-ak6g3) (CC BY 4.0). Download the version **without augmentation**, pick 20 different photos, type in the readings. Condition: `public roboflow`.
- The Oxford BP and glucose meter photos ([Finnegan et al. 2019](https://eng.ox.ac.uk/lcmt/resources/resources-seven-segment)), if the authors send them; the download link is broken, so the dataset was requested from the authors by email. Condition: `public oxford`. Cite the paper; use for testing only.

The extra set is reported separately. The pass decision uses the main set.

### B5. Procedure

From `tools/ocr-bench`:

```
# 1. list the photos into a truth file, then fill it in by hand (rule 4)
python3 bench.py template photos/bp --device bp --out truth_bp.csv
python3 bench.py template photos/glucose --device glucose --out truth_glu.csv
#    combine: glucose rows below the BP rows -> truth.csv

# 2. Tesseract variants
python3 bench.py run-tesseract photos --truth truth.csv --out pred_tesseract.csv
python3 bench.py run-tesseract photos --truth truth.csv --prep gray --engine tesseract-gray --out pred_tesseract_gray.csv
python3 bench.py run-tesseract photos --truth truth.csv --lang ssd --engine tesseract-ssd --out pred_tesseract_ssd.csv

# 3. ML Kit: run on the phone, copy tokens_mlkit.jsonl to the laptop
python3 bench.py from-tokens tokens_mlkit.jsonl --truth truth.csv --engine mlkit --out pred_mlkit.csv

# 4. score everything into one report
python3 bench.py score --truth truth.csv --pred pred_*.csv --out report.md
```

The report gives each measure per engine, per device and per condition. Add the 95% interval from the table in B2 (or the scorer, once it prints it).

### B6. Decision

1. Choose the engine with the highest field accuracy **whose silent errors are ≤ 5%**, separately for BP and glucose.
2. If the best engine passes (B2), use it in the app for US-07 / US-08.
3. If no engine reaches 80%, in this order:
   - crop the photo to the screen before OCR (camera guide frame, or a screen detector) and score again;
   - if still below 80%, keep OCR only for the conditions where it passes, and send the others straight to manual entry with the photo visible (US-09);
   - record the result and the decision in "Changes to the plan" in `PLAN.md`.
4. Conditions that fail (for example `glare`) become hints in the camera screen ("avoid reflections", "hold the phone straight").

### B7. Risks

| Risk | What we do |
|---|---|
| Test devices not ready by Dec 10 | Start with the public set; take our photos as soon as devices arrive |
| Only one brand of each device | Public extra set; note the limit in the report |
| Glucose meter shows mg/dL only | Note it; mmol/L decimals are then tested with public photos only |
| Truth values typed wrong | Second person checks every row (B4 rule 4) |
| Results close to 80% | Extend to 50 photos per device (B2) |

### B8. Schedule

| Date | Step | Who |
|---|---|---|
| Dec 3–7 | This plan agreed by the team; public extra set labelled | Phak |
| by Dec 10 | Test devices ready | Team (Rith's checklist) |
| Dec 11–14 | Take and label the 40 main photos; second-person check | Phak + one teammate |
| Dec 15–18 | Run all engines, score, write `report.md` | Phak |
| Dec 23 | Present result and engine choice at Sprint 1 review | Phak |

### Sign-off

Plan agreed by the team: _____________ (names) · date _____________
