# UI Reference Spec & Checklist (Phayuk & Phak)

Design takeaways from inspecting public screenshots of **Glooko**, **Health2Sync**, and **Blood Snap**, mapped to our E-Health Monitoring App modules. All copy must go through per-module i18n/l10n files (`km` default, `en` second) with generous Khmer line-height (`1.65`) and ≥ 44 px / 44 dp touch targets.

---

## 1. For Phayuk — Accounts, Doctor Dashboard & Links (`US-03`, `US-12`)

### A. Doctor Dashboard (`web/src/pages/DashboardPage.tsx`) — *Glooko Population Tracker pattern*
- [ ] **Clean white/grey table:** No vertical cell borders; light grey header row (`#F8FAFC`) with crisp horizontal row dividers so the table stays uncluttered.
- [ ] **Attention-first sorting:** Keep patients with out-of-range readings or missed days at the top, with sortable headers (`Patient`, `Latest`, `7d Avg`).
- [ ] **Stacked Patient cell:** Line 1 = patient name (bold); Line 2 = muted metadata (age / condition / phone).
- [ ] **Color-coded flag pills:** Keep clear semantic status badges (green = Normal, red/coral = High, amber = Low, grey = Missed) with **icon + label + color** (never color alone).
- [ ] **Live API wiring:** Replace demo seed data in `DashboardPage.tsx` with the real linked-patients endpoint (`GET /api/v1/patients` / doctor summary) once ready.

### B. Family & Caretaker Links (`mobile/lib/screens/links/`, `web/src/pages/admin/LinksPage.tsx`) — *Health2Sync Partners pattern*
- [ ] **Simple Partners list:** Show each linked doctor, caretaker, or family member in a clean card with name, role badge, and access status (`Active` / `Pending`).
- [ ] **Prominent "Invite" CTA:** One clear button (**Generate 6-digit invite code**) that displays the code in large, high-contrast digits with a **24-hour expiry note** and one-tap **Copy / Share**.
- [ ] **Redeem code flow:** Caretaker / family / doctor enters the 6-digit code in a single large input field with clear Khmer error messages (expired, invalid, already linked).
- [ ] **Instant revoke + Undo:** Removing a link revokes patient access immediately (`403` on next API call) and shows a confirmation/undo toast.

---

## 2. For Phak — Mobile OCR Flow (`US-07`, `US-08`, `US-09`)

### A. Screen 1: Camera Viewfinder (`mobile/lib/screens/record/ocr_screen.dart`) — *Blood Snap pattern*
- [ ] **Full-bleed live camera preview** with a minimal translucent top bar: `Close (X)` on left, device mode pill (`BP` / `Glucose`) in center, and `Flash` toggle on right.
- [ ] **White rectangular LCD bounding-box overlay:** Centered white corner-bracket frame sized to fit a 7-segment BP monitor or glucose meter LCD screen.
- [ ] **In-frame guidance:** Short Khmer/English hint right below the box (e.g. *"Align the device screen inside the frame"* / *"ដាក់អេក្រង់ឧបករណ៍ក្នុងស៊ុម"*), plus an example hint pill (`120 / 80` or `110 mg/dL`).
- [ ] **Large bottom controls:** Prominent centered circular **Shutter** button (≥ 64 dp for elderly users) + a **Gallery** button beside it to pick an existing photo.

### B. Screen 2: Frozen Photo + Validation Bottom Sheet (`US-09` fallback)
- [ ] **Frozen preview + cropped LCD thumbnail:** Freeze the captured photo at the top (or show a clear cropped thumbnail of the LCD inside the sheet) so the user can visually compare the numbers against the real screen.
- [ ] **Slide-up editable bottom sheet:**
  - **BP mode:** 3 equal-width large numeric boxes side by side — **SYS** (`mmHg`), **DIA** (`mmHg`), **PULSE** (`bpm`) — pre-filled from OCR, each tappable for instant correction (e.g. fixing an `8` misread as `0`).
  - **Glucose mode:** 1 large numeric box (`mg/dL` or `mmol/L`) pre-filled from OCR.
- [ ] **Low-confidence / failed OCR fallback:** If OCR cannot read the screen (or confidence is low), keep the photo visible, show a friendly Khmer message explaining why, and let the user type the numbers manually without losing the photo.
- [ ] **Clear action buttons:** **Retake** (secondary outlined) and **Confirm & Save** (primary filled, full-width), using the same safe-limit validation as manual entry.

---

## 3. Shared Polish Already Applied on `feat/polish-reports-ui` (Rith)
- **Shaded green normal-range band** (`#e6f6ec` fill + `#4ade80` dashed target bounds) on both Web (`Charts.tsx`, `app.css`) and Mobile (`tokens.dart`).
- **3-card Glooko-style period KPI strip** on the Web Patient Overview (`PatientPage.tsx`): Average BP (with min/max), Average Blood Sugar (with min/max), and Days Recorded / Out-of-range status.
