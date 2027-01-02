# OCR Spike Report (Sprint 1, #23 / #59)

**Owner:** SOPHEAP SOTHIPHAK (Phak)  
**Date:** 2026-12-17  
**Goal:** Compare offline OCR engines on real 7-segment glucose meter photos (`tools/ocr-bench`) and decide the engine and next steps for US-08, US-07, and US-09.

## 1. Test Set
- **Glucose meter photos:** 18 real glucometer LCD photos from the public `Glucometer.v1i.yolov8` dataset (`bright straight`: 6, `bright tilted`: 7, `dim straight`: 2, `dim tilted`: 3), used while physical team test devices are still pending (per `docs/test-plan.md` B7).
- **BP monitor (US-07, Sprint 2):** Public `chakibmed/bp-monitor-seven-segment` dataset identified for Sprint 2 benchmarking.

## 2. Results

### Tesseract variants (`tools/ocr-bench/bench.py`, 18 glucose photos)

| Engine | Field accuracy | Reading accuracy | Silent errors | Fallback rate | Result |
| --- | --- | --- | --- | --- | --- |
| `tesseract` (full-frame) | 8% | 0% | 0% (limit ≤ 5%) | 83% | FAIL |
| `tesseract-gray` (`--prep gray`) | 6% | 0% | 0% (limit ≤ 5%) | 89% | FAIL |
| `tesseract-bw` (`--prep bw`) | 6% | 0% | 0% (limit ≤ 5%) | 89% | FAIL |
| `tesseract-crop` (50% center crop) | 0% | 0% | 0% (limit ≤ 5%) | 100% | FAIL |
| `tesseract-crop-bw` (50% crop + bw) | 6% | 0% | 0% (limit ≤ 5%) | 83% | FAIL |

### On-device Google ML Kit (Android `pixel34` emulator, 20 full-frame glucose photos)
- **Prefilled readings:** 8 / 20 (40%) with clean numeric values (`160`, `490`, `82`, `96`, `194`, `23`, `183`, `138` mg/dL) and zero background-text garbage.
- **Manual fallback (`US-09`):** 12 / 20 (60%) safely fell back (`no number found` or outside `20–600 mg/dL` safe limits), preventing silent wrong values.

## 3. Observations
1. **ML Kit clearly outperforms Tesseract** on full-frame real photos (40% prefill vs 0–8% for Tesseract variants) and runs 100% offline on-device.
2. **Background & brand text distract OCR:** Full-frame photos caused ML Kit to lock onto printed brand text (`On Call Plus`, `ACCU-CHEK`, `ONETOUCH`) instead of faint 7-segment LCD digits.
3. **Unit edge case fixed:** ML Kit occasionally read `mg/dL` as `mgldL` or `mg/d`; updated `glucose_parser.dart` and `parse.py` to accept truncated `mg/d` without false unit flags.

## 4. Decision (`docs/test-plan.md` B6)
1. **Use on-device Google ML Kit** as the offline OCR engine for the mobile app (already wired for US-08 in `#129`).
2. **Next accuracy step:** Add a camera guide frame / screen crop before ML Kit so printed logos and backgrounds are excluded, then re-benchmark on the team's physical glucose meter and BP monitor photos.
3. **Safety net (`US-09`):** Keep safe-range bounds (`20–600 mg/dL`) and manual-entry fallback with the photo visible whenever confidence is low or digits are missed.

## 5. Sprint 2 Update — Offline 7-Segment TFLite BP Benchmark (`US-07`, 2027-01-02)
- **Test set:** 26 real 7-segment BP monitor photos from `chakibmed/bp-monitor-seven-segment` (`readings/test`), evaluated via `tools/ocr-bench/bench_bp_colab.ipynb` using the exact `SevenSegBpReader` + `seven_seg_digit.tflite` (v3, 130 KB, 100% offline) pipeline.
- **Key improvements:**
  1. Trained `seven_seg_digit.tflite` v3 on real + multi-style synthetic digits (including hooked `7`, open `6`/`9`).
  2. Added `mergeVerticalFragments()` to reconnect split `7`-segment strokes without merging rows.
  3. Added 3-pass adaptive-threshold retry (`offset=10.0, radiusDiv=12` and `rx=1, offset=12.0`) for faint bezel-adjacent digits, leading heart-icon gap trimming (`694 → 94`), tightened `isNarrowOne` (`< 0.27`), and `alignRowBaseline()` to clip `"mmHg"` label bleed back to the row's shared digit baseline.

| Metric | Baseline (before fixes) | Final (`SevenSegBpReader` + v3 TFLite) | Target (`NFR-06`) |
| --- | --- | --- | --- |
| **Prefilled readings** | 14 / 26 (53.8%) | **25 / 26 (96.2%)** | — |
| **All-3 fields exact (SYS/DIA/PUL)** | 12 / 26 (46.2%) | **24 / 26 (92.3%)** | — |
| **Field accuracy (78 fields)** | 40 / 78 (51.3%) | **74 / 78 (94.9%)** *(SYS 92.3%, DIA 96.2%, PUL 96.2%)* | **≥ 80% (PASS)** |
| **Safe fallback (`US-09`)** | 12 / 26 (46.2%) | 1 / 26 (3.8%) | — |

- **Why we did not use end-to-end YOLO digit detection:** A synthetic-trained YOLOv8n 10-class detector (`12.1 MB`) scored only `55.1%` field accuracy (`13/26` all-3 exact) on the same 26 real BP photos due to synthetic-to-real domain gap, whereas `SevenSegBpReader` + v3 CNN achieved **`94.9%`** at **93× smaller size (`130 KB`)**.
