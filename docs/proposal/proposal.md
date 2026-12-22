# Proposal and Architecture Design

- **Team:** Team 4
- **App name:** E-Health Monitoring App
- **Team repository URL:** https://github.com/Chumdararith-LOU/E-Health-monitoring-app
- **Report written by:** SOPHEAP SOTHIPHAK (reviewed by LOU CHUMDARARITH, PHOLL CHANPHAYUK, SARITH SEYLA)
- **Date:** 2026-12-22

## 1. The problem and the users

Patients with hypertension or diabetes in Cambodia often track their morning blood pressure and blood glucose on paper notebooks, which are easily lost, hard for elderly patients to maintain, and difficult for doctors or family members to review between clinic visits. Our users are **patients** and **caretakers** (who record daily morning readings on mobile by typing or photographing the meter screen), **family members** (read-only monitoring), **doctors** (who review 7/30/90-day trends, charts, and out-of-range flags on the web), and **admins** (who manage roles and custom health fields), with Khmer (`km`) as the default language and English (`en`) second. The app needs cloud infrastructure so readings and meter photos recorded on a patient's phone are stored durably, validated asynchronously without blocking the user, and shared securely in real time with linked doctors and family members across multiple Availability Zones.

## 2. Features

### Minimum features (we commit to these)

| # | User story | How we will show it works in the demo |
|---|---|---|
| 1 | As a patient or caretaker, I want to photograph my BP monitor or glucose meter and upload the reading so that I do not have to type the numbers by hand (US-07, US-08). | Pick or capture a meter photo in the app; on-device ML Kit + TFLite OCR pre-fills the numbers in Khmer, the user confirms and saves, the photo uploads to `team4-photos` (`incoming/`), and `team4-check-photo` validates and moves it to `photos/`. |
| 2 | As a user, I want to sign up, sign in, and link my doctor, caretaker, or family member by invite code so that only approved people can view my health data (US-01, US-03). | Sign in as a patient, generate a 6-digit invite code, link a doctor account, verify the doctor sees the patient's readings, then revoke the link and confirm access is blocked immediately. |
| 3 | As a patient or doctor, I want to view history, max/min/average summaries, and trend charts over 7, 30, or 90 days so that I can spot out-of-range readings early (US-06, US-10, US-11). | Open the web portal as a linked doctor, switch between Khmer and English (US-15), select 7/30/90-day periods, and inspect the calculated max/min/average and line charts with normal-range bands. |
| 4 | As a user, I want to finish entering a reading by hand with the photo still visible when OCR cannot read a blurry display so that I never lose a daily reading (US-09). | Upload an unreadable/blurry meter photo; the app displays a Khmer fallback message with the photo visible (plus a manual display-crop box) so the user can type and save the reading safely. |

### Stretch goals (only after the minimum works)

- **Amazon CloudFront CDN (`team4-cdn`)** in front of `team4-alb` for HTTPS edge caching of the React web portal.
- **Additional event-driven Lambda functions:** `team4-record-photo` (records accepted photo metadata in RDS), `team4-clean-photo` (cleans up DB links on S3 delete), and `team4-send-reminder` (EventBridge daily morning reminder for US-17).
- **PDF report export (US-18)** and **offline mobile reading queue with auto-sync (US-20)**.

## 3. Architecture

[Explore the architecture in Archboard](https://archboard.rathpisey.site/share/YX0WSrCyEGHlDMND9VDqXQ)

![Architecture diagram](../architecture/architecture.svg)

### How a request moves through it

1. The patient's mobile app (or doctor's browser) sends an HTTPS request (`POST /readings` or `GET /patients/:id/summary`) through the Internet Gateway to the Application Load Balancer `team4-alb` in the public subnets (`team4-public-a`, `team4-public-b`).
2. `team4-alb` forwards the HTTP request on port `3000` to one of the Dockerized Express API + React Web instances (`team4-app-a` or `team4-app-b`) in the private application subnets (`team4-priv-app-a`, `team4-priv-app-b`), which only accept traffic from `team4-alb`'s security group.
3. `team4-app-a` (or `team4-app-b`) validates the JWT and patient-link access, reads or writes the reading record in `team4-rds-pg` (PostgreSQL on port `5432`, accessible only from the app security group), and returns a presigned S3 upload URL when a meter photo is attached.
4. The user sees the saved reading immediately in the app and updated trend charts, while application and ALB logs stream to `team4-logs` (CloudWatch).

**Event flow.** When the mobile app uploads a BP or glucose meter photo into the `incoming/` prefix of `team4-photos` (Amazon S3), the `ObjectCreated:Put` event asynchronously triggers the Lambda function `team4-check-photo` (Python 3.12, `LabRole`, 128 MB, 10 s), which validates the file extension (`.jpg`, `.jpeg`, `.png`) and size (`<= 5 MB`), copies valid photos to `photos/` or invalid files to `rejected/`, deletes the original from `incoming/` (preventing any trigger loop), and logs the result to `/aws/lambda/team4-check-photo` in `team4-logs`.

### Design decisions

| Decision | Why | What we give up |
|---|---|---|
| Two Availability Zones (`us-east-1a`, `us-east-1b`) | Required by ALB and RDS subnet groups, and keeps the web/API tier running if one AZ fails (`team4-app-a` + `team4-app-b` behind `team4-alb`). | Higher compute cost for running two EC2 instances instead of one. |
| Database choice and access (`team4-rds-pg` + `team4-rds-pg-standby` in private DB subnets) | Managed PostgreSQL (via Drizzle ORM; local dev uses SQLite) handles concurrent multi-user writes, automated daily backups (NFR-08), and Multi-AZ synchronous replication to `team4-rds-pg-standby` in `us-east-1b`; private DB subnets block all direct internet access and allow port `5432` only from the app security group. | Multi-AZ doubles RDS hourly cost when running (~30.88 USD/mo vs ~15.44 USD/mo Single-AZ), so we destroy it with Terraform between lab sessions to stay within the 50 USD Learner Lab budget. |
| Single NAT Gateway (`team4-nat-gw` in `team4-public-a`) | Lets private EC2 instances pull Docker images and reach AWS APIs/SES without public IPs while saving ~32 USD/month compared to running two NAT Gateways. | If `us-east-1a` fails, outbound internet from `team4-app-b` is interrupted until a NAT Gateway is recreated in `us-east-1b` (inbound traffic via `team4-alb` still works). |
| On-device OCR + S3/Lambda async photo validation | Running ML Kit + TFLite 7-segment OCR on the phone avoids paid cloud Vision APIs and works offline; offloading file validation to `team4-check-photo` keeps EC2 CPU free during bursts. | Slightly larger mobile app (~130 KB TFLite model) and eventual consistency for photo validation status. |

### If one Availability Zone fails

If `us-east-1a` fails, `team4-app-a`, `team4-nat-gw`, and the primary database instance `team4-rds-pg` stop working. However, `team4-alb` (which spans both `us-east-1a` and `us-east-1b`) automatically routes incoming requests to the healthy instance `team4-app-b` in `us-east-1b`, Amazon RDS automatically fails over to the synchronous standby `team4-rds-pg-standby` in `team4-priv-db-b`, and regional services outside the VPC (`team4-photos` S3 bucket, `team4-check-photo` Lambda, and `team4-logs` CloudWatch) continue running without interruption. Only outbound internet from `team4-app-b` via `team4-nat-gw` is paused until a NAT Gateway is recreated in `team4-public-b`.

## 4. AWS services

| Service | Block name(s) in the diagram | What it does in our app | Why this service (one line) |
|---|---|---|---|
| Amazon VPC | `team4-vpc`, `team4-public-a`, `team4-public-b`, `team4-priv-app-a`, `team4-priv-app-b`, `team4-priv-db-a`, `team4-priv-db-b` | Isolates public load-balancer subnets from private app and database subnets across two AZs | Standard 3-tier network isolation so EC2 and RDS never get public IPs |
| Application Load Balancer | `team4-alb` | Terminates HTTP/HTTPS traffic and balances requests across `team4-app-a` and `team4-app-b` | Native Layer-7 health checks and multi-AZ routing across our two app servers |
| NAT Gateway | `team4-nat-gw` | Provides outbound internet access for private EC2 instances (Docker pulls, package/SES calls) | Managed outbound routing without exposing private instances to inbound internet traffic |
| Amazon EC2 (Auto Scaling) | `team4-app-a`, `team4-app-b` | Runs the Dockerized Node.js/Express API and React web portal on port `3000` | Simple, Learner-Lab-supported compute for our modular monolith API and web app |
| Amazon RDS (PostgreSQL) | `team4-rds-pg`, `team4-rds-pg-standby` | Stores users, patient links, readings, custom fields, and photo metadata with Multi-AZ failover and daily backups | Managed relational DB with automatic AZ failover, automated backups, and strict SQL schema integrity |
| Amazon S3 | `team4-photos` | Stores uploaded BP/glucose meter photos under `incoming/`, `photos/`, and `rejected/` | Durable, cheap object storage with native `PUT` event notifications for Lambda |
| AWS Lambda | `team4-check-photo` | Validates uploaded photo type (`.jpg`/`.png`) and size (`<= 5 MB`) and moves files out of `incoming/` | Serverless pay-per-run background processing that scales automatically during upload bursts |
| Amazon CloudWatch | `team4-logs` | Collects ALB telemetry, EC2 logs, and `/aws/lambda/team4-check-photo` execution logs | Built-in observability and alarms with zero extra infrastructure to manage |

## 5. Cost estimate

Make the estimate in the AWS Pricing Calculator (Lab 8) for **one month** of the demo setup, in `us-east-1`.

- **Shared link to the estimate:** https://calculator.aws/#/estimate?id=bcf176bbe0e0b22c8635979a718ed98903bc3a68
- **Monthly total (USD):** 89.56 USD
- **The three most expensive items:**

| Item | Settings | Monthly cost (USD) |
|---|---|---|
| Amazon VPC — NAT Gateway (`team4-nat-gw`) | 1 NAT Gateway, `us-east-1`, 730 hrs/mo, 10 GB data processed | 33.30 |
| Elastic Load Balancing — Application Load Balancer (`team4-alb`) | 1 ALB, `us-east-1`, 1 GB/hr processed bytes (~1 LCU) | 22.27 |
| Amazon EC2 (`team4-app-a`, `team4-app-b`) | 2 × `t3.micro`, Linux, On-Demand (730 hrs/mo), 20 GB `gp3` EBS each | 18.38 |

*(Remaining services in the estimate: Amazon RDS for PostgreSQL 1 × `db.t3.micro` Single-AZ On-Demand + 20 GB `gp3` = 15.44 USD — enabling Multi-AZ standby `team4-rds-pg-standby` adds +15.44 USD/mo when active; Amazon S3 Standard 5 GB + 10,000 PUT & 10,000 GET = 0.17 USD; AWS Lambda 10,000 reqs/mo 128 MB 1000 ms = 0.00 USD Free Tier. Upfront: 0.00 USD; 12-month total: 1,074.72 USD.)*

![Pricing Calculator estimate summary](images/01-cost-estimate.png)

Each Learner Lab account has 50 USD. Which resources must you delete or stop at the end of every session to stay within it?

- **Delete at the end of every lab/demo session (billed hourly even when idle):** the **NAT Gateway (`team4-nat-gw`)** (~0.045 USD/hr), the **Application Load Balancer (`team4-alb`)** (~0.0225 USD/hr), and any unattached **Elastic IPs** (~0.005 USD/hr).
- **Stop (or destroy via Terraform) at the end of every session:** both **EC2 instances (`team4-app-a`, `team4-app-b`)** and the **RDS PostgreSQL instance (`team4-rds-pg`)**, leaving only low-cost/free serverless resources (`team4-photos` S3 bucket and `team4-check-photo` Lambda) between sessions.

## 6. Team and roles

| Member | Student ID | Role | Owns in the diagram | Backup for |
|---|---|---|---|---|
| LOU CHUMDARARITH | e20220360 | Infrastructure | `team4-vpc`, subnets, `team4-alb`, `team4-nat-gw`, `team4-app-a`, `team4-app-b`, `team4-logs` | Backend |
| PHOLL CHANPHAYUK | e20220554 | Backend | API auth/links, `team4-rds-pg`, `team4-photos`, `team4-check-photo` | Infrastructure |
| SARITH SEYLA | e20221116 | Frontend | React web portal & Flutter reading screens, how clients call `team4-alb` and S3 presigned URLs | Quality and documents |
| SOPHEAP SOTHIPHAK | e20221038 | Quality and documents | `docs/architecture/architecture.svg`, `README.md`, `docs/proposal/proposal.md`, OCR & test plan | Frontend |

## 7. Risks

| Risk | What we will do if it happens |
|---|---|
| AWS Academy Learner Lab blocks a service (e.g. IAM role creation, CloudFront, or SES production access) | Use the pre-created `LabRole` and `LabInstanceProfile` only; keep CloudFront as a stretch goal (serve directly through `team4-alb`) and keep SES in verified-email sandbox mode or log reset links in demo mode. |
| Exceeding the 50 USD Learner Lab credit before the final demo | Provision everything with Terraform so we can run `terraform destroy` at the end of each lab session (especially NAT Gateway, ALB, EC2, and RDS) and spin up fresh in minutes before demos. |
| 7-segment LCD OCR misreads BP or glucose screens due to glare or angle | Combine on-device ML Kit with our offline 130 KB TFLite 7-segment model, auto-rotation, and interactive display-crop fallback (`Frame the display`), and always require user confirmation before saving (US-09). |
| Bus factor (only one member understands Terraform or Lambda) | Every role has a named backup in Section 6, and all infrastructure, Lambda code, and docs are merged via reviewed pull requests on GitHub. |

## 8. Plan until the next milestone

| Task | Owner | Done when | Due |
|---|---|---|---|
| Provision VPC, 2-AZ subnets, security groups, ALB, NAT Gateway, and 2× EC2 via Terraform | LOU CHUMDARARITH | `team4-alb` returns `200 OK` from both `team4-app-a` and `team4-app-b` | 2026-12-30 |
| Deploy RDS PostgreSQL (`team4-rds-pg`), Drizzle migrations, S3 `team4-photos`, and `team4-check-photo` Lambda | PHOLL CHANPHAYUK | API reads/writes RDS and S3 `incoming/` upload triggers Lambda into `photos/` | 2027-01-03 |
| Connect React web portal and Flutter mobile app to `team4-alb` and S3 presigned photo upload | SARITH SEYLA | End-to-end login, reading entry, and doctor charts work against AWS | 2027-01-07 |
| Run end-to-end acceptance tests, BP/glucose OCR accuracy checks, and update architecture/docs | SOPHEAP SOTHIPHAK | All 4 minimum user stories verified on AWS and PR merged to `main` | 2027-01-10 |

## AI note (optional)

We used an AI coding assistant to draft the initial proposal structure and check our AWS architecture against Learner Lab constraints. We verified every resource name, role, and event flow against our existing `docs/lambda/lambda-plan.md`, `docs/requirements.md`, and the AWS Pricing Calculator before committing.

---

## Before the leader sends

- [ ] The read-only Archboard link opens in a private window without signing in and shows the same version as the SVG.
- [ ] The diagram was exported from the editor with **Export SVG picture** and is at `docs/architecture/architecture.svg`.
- [ ] The SVG reopens in Archboard with editable blocks. The network, compute, data and event paths match our report.
- [ ] GitHub shows the diagram and cost screenshot. Explore the diagram opens in the course workspace.
- [ ] **Check the repository** on the course website shows every file as **Ready**.
- [ ] Every member has read this report and agrees with it.
- [ ] The reviewed pull request is merged. The leader will send the latest commit.
