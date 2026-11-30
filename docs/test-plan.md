# Test plan (T75)

**Owner:** SOPHEAP SOTHIPHAK · **Dates:** 2026-12-03 to 2026-12-07 · **Milestone:** Design reviewed 2026-12-09
**GitHub:** [#18](https://github.com/Chumdararith-LOU/E-Health-monitoring-app/issues/18) · sub [#58](https://github.com/Chumdararith-LOU/E-Health-monitoring-app/issues/58) (acceptance tests) · [#59](https://github.com/Chumdararith-LOU/E-Health-monitoring-app/issues/59) (OCR benchmark)

Two parts:

- **A. Acceptance tests** for the five roles (#58). To be written from the teacher's requirements and user stories.
- **B. OCR benchmark** (#59): how we measure whether OCR reads the BP monitor and the glucose meter well enough (US-07, US-08, US-09).

---

## A. Acceptance tests per role (#58)

_To do: one table per role (Patient, Caretaker, Family, Doctor, Admin). Each row is a test case taken from the acceptance criteria in the teacher's requirements and user stories. Do not add criteria that are not in that document._

| ID | Role | Story | Steps | Expected result | Pass? |
|---|---|---|---|---|---|
| AT-P-01 | Patient | US-… | | | |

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
