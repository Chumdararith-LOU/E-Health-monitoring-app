# Lambda Plan

- **Team:** Team 4
- **Project name:** E-Health Monitoring App
- **Team repository URL:** https://github.com/Chumdararith-LOU/E-Health-monitoring-app
- **Lab session date:** 2026-12-13
- **Members present:** LOU CHUMDARARITH, PHOLL CHANPHAYUK, SARITH SEYLA, SOPHEAP SOTHIPHAK
- **Report written by:** LOU CHUMDARARITH

---

## 1. Our app and where Lambda fits

Our E-Health Monitoring App lets patients record their blood pressure and blood glucose every morning, either by typing the numbers or by taking a photo of the device screen. Doctors, caretakers, and family members follow those readings through reports in Khmer and English. Background jobs like checking uploaded device photos, recording photo details, and cleaning up deleted photos fit Lambda well because they can run automatically after an upload or delete without making the user wait on our EC2 server.

## 2. Event inventory

| # | When ___ happens (the event) | Event source (service and event type) | Function name | Then ___ (what the function does) | Result goes to | Now / Later |
|---|---|---|---|---|---|---|
| 1 | A patient uploads a BP monitor or glucose meter photo | S3 `team4-photos-<Account ID>`, `ObjectCreated:Put` in `incoming/` | `team4-check-photo` | Checks file type (`.jpg`, `.jpeg`, `.png`) and size (under 5 MB), moves valid photos to `photos/` and bad files to `rejected/`, and deletes the original from `incoming/` | S3 `photos/` or `rejected/` and `/aws/lambda/team4-check-photo` | Now |
| 2 | A checked photo lands in the accepted folder | S3 `team4-photos-<Account ID>`, `ObjectCreated:Put` in `photos/` | `team4-record-photo` | Saves the photo key, file size, and upload time so the reading can link to it | `team4-photos` database table and CloudWatch Logs | Now |
| 3 | A patient deletes a reading photo | S3 `team4-photos-<Account ID>`, `ObjectRemoved:Delete` in `photos/` | `team4-clean-photo` | Removes the matching photo link from the database for privacy and logs the cleanup | Database and `/aws/lambda/team4-clean-photo` | Now |
| 4 | Morning reminder time arrives | EventBridge daily schedule | `team4-send-reminder` | Finds patients who have not logged a morning reading yet and sends a Khmer or English reminder | Patient notification log and delivery service | Later |
| 5 | An out-of-range reading is saved | SNS or SQS message from the API | `team4-alert-doctor` | Sends a short alert to the linked doctor about a high or low BP or glucose reading | Doctor email and alert log | Later |

## 3. The first function we will build

| Item | Our answer |
|---|---|
| Function name | `team4-check-photo` |
| User story it serves | US-07 & US-08: "As a patient or caretaker, I want to photograph the BP monitor or glucose meter so that the numbers can be filled in and the photo kept with the reading." |
| Trigger | Bucket: `team4-photos-<Account ID>` · Event type: `PUT` (`ObjectCreated:Put`) · Prefix filter: `incoming/` · Suffix filter: none (our code checks `.jpg`, `.jpeg`, `.png` so bad files still get moved to `rejected/`) |
| What it reads from the event | Bucket name and URL-decoded object key from `event['Records'][i]['s3']` |
| What it does, step by step | 1. Skip folder markers or keys outside `incoming/`. 2. Call `head_object` to get file size (if already gone, log `already handled` and skip). 3. Check that the extension is `.jpg`, `.jpeg`, or `.png` and size is between 1 byte and 5 MB. 4. Copy to `photos/` if valid, or `rejected/` if invalid. 5. Delete the original file from `incoming/`. 6. Log one line to CloudWatch. |
| What it writes, and where | Copies the file to `photos/` or `rejected/` inside `team4-photos-<Account ID>`, deletes it from `incoming/`, and writes one log line to `/aws/lambda/team4-check-photo` |
| Runtime | Python 3.12 |
| Execution role | `LabRole` |
| Memory and timeout | `128 MB`, `10 seconds` (a head check, copy, and delete in S3 finish in under 1 second, and 10 seconds leaves enough room for a cold start) |
| What it writes to CloudWatch Logs | `accepted incoming/bp-01.jpg (52310 bytes) -> photos/bp-01.jpg` (or `rejected incoming/notes.pdf (12000 bytes, invalid type) -> rejected/notes.pdf`) |
| What happens if it fails | Lambda retries a failed S3-triggered run automatically, and the file stays in `incoming/` until a run succeeds |

### Loop check

- Does it write into the bucket that triggers it? **Yes**
- If yes, what stops its own output from starting it again? The S3 trigger only watches the `incoming/` prefix for `PUT` events. Our function only writes to `photos/` and `rejected/`, so its own output never matches `incoming/` and cannot start another run.

## 4. Event flow

![Event flow for the first function](images/01-event-flow.png)

*Flow: Patient uploads a device photo to `incoming/` in S3 -> S3 `PUT` triggers `team4-check-photo` -> Lambda moves valid photos to `photos/` or invalid files to `rejected/` and logs to CloudWatch.*

## 5. Test plan

| # | What we do | What we expect to see |
|---|---|---|
| 1 | Upload `bp-01.jpg` (valid `.jpg` under 5 MB) to `incoming/` | File moves to `photos/bp-01.jpg`, disappears from `incoming/`, and CloudWatch logs `accepted incoming/bp-01.jpg (...) -> photos/bp-01.jpg` |
| 2 | Upload `notes.pdf` (wrong file type) to `incoming/` | File moves to `rejected/notes.pdf`, disappears from `incoming/`, and CloudWatch logs `rejected incoming/notes.pdf (..., invalid type) -> rejected/notes.pdf` |
| 3 | Upload a 6 MB `.jpg` (too large) to `incoming/` | File moves to `rejected/...`, disappears from `incoming/`, and CloudWatch logs `rejected ... (..., too large) -> rejected/...` |
| 4 | Upload `test.jpg` directly into `photos/` (wrong prefix) | Trigger does not fire and no new CloudWatch log appears (proves no infinite loop) |

## 6. Evidence (if you built a prototype today)

We tested `team4-check-photo` in the AWS Learner Lab (`Project = team4` tag). Screenshots of the S3 trigger and CloudWatch Logs are added below.

![The function's overview showing its S3 trigger](images/02-trigger.png)

![CloudWatch Logs showing one run of the function](images/03-log.png)

## 7. Who did what

| Member | Part of the work today |
|---|---|
| LOU CHUMDARARITH | Wrote `docs/lambda/lambda-plan.md`, built `team4-check-photo` and unit tests, and tested in AWS Learner Lab |
| PHOLL CHANPHAYUK | Helped define auth/doctor alert events and reviewed the Lambda design |
| SARITH SEYLA | Helped define reading photo cleanup and morning reminder events plus test cases |
| SOPHEAP SOTHIPHAK | Helped define the BP and glucose OCR upload flow and reviewed the report |

## 8. Questions

1. **Why is the work of your first function better done by a Lambda function than by the code on your EC2 web server?**
   When a patient uploads a device photo, they do not need to wait on the API while we check the file and sort it into folders. Running `team4-check-photo` in Lambda keeps our EC2 API focused on fast requests and means we only pay when photos actually arrive.

2. **Choose one event from your table that would not suit Lambda, or that you marked Later. Why not, or what is missing?**
   We marked `team4-send-reminder` as Later because it needs an EventBridge daily schedule and a live notification service, which we have not set up yet. Also, live user screens like loading a patient's 90-day report chart would not fit an event-driven S3 Lambda because the doctor is waiting on the page for an instant answer from our EC2 API.

3. **Fifty users upload a file in the same minute. What does Lambda do, and what would your EC2 web server have to do to handle the same work itself?**
   Lambda automatically starts many copies of `team4-check-photo` in parallel so all 50 uploads get checked right away without slowing down the rest of the app. If our EC2 web server did all that file checking and copying itself, 50 uploads in one minute could fill up its memory or CPU and make the doctor portal lag unless we added a job queue and extra servers.

---

## Before the leader sends

- [x] Every name follows the naming rules above.
- [x] The event inventory has at least four rows from at least two user stories.
- [x] Section 3 is complete, including the loop check.
- [ ] Every picture shows in the Workspace tab of the course website.
- [ ] The pull request is merged into `main`.
- [x] The Lab 6 resources are deleted, and any prototype function and bucket are either deleted or named by the rules above.
