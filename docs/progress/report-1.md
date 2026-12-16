# Progress Report 1

**Team name:** Team 4  
**Project title:** E-Health Monitoring App  
**Course:** ITC I5-GIC Cloud Computing  
**Repository:** [Chumdararith-LOU/E-Health-monitoring-app](https://github.com/Chumdararith-LOU/E-Health-monitoring-app)  
**Target date:** 2026-12-14  

## Team and roles

| Student ID | Name | Role | Focus |
| --- | --- | --- | --- |
| `e20220360` | LOU CHUMDARARITH | Infrastructure (Team Leader) | AWS VPC, ALB, EC2 ASG, RDS, S3, Lambda, Terraform, shared/reports code |
| `e20220554` | PHOLL CHANPHAYUK | Backend | Accounts module, auth API, OpenAPI contract, doctor/patient links |
| `e20221116` | SARITH SEYLA | Frontend | Readings module, web & mobile blood pressure and glucose logging |
| `e20221038` | SOPHEAP SOTHIPHAK | Quality and documents | OCR flow, test plan, QA checks, documentation |

## Summary

We built our E-Health Monitoring App monorepo with a Node.js Express API, a React web portal, and a Flutter mobile app, and we designed and coded the AWS infrastructure in Terraform for `us-east-1`. Our prototype S3 photo-check Lambda (`team4-check-photo`) already ran and passed in AWS Learner Lab, and the full VPC, ALB, EC2 Auto Scaling Group, and RDS PostgreSQL stack is ready in `infra/terraform/` to apply and capture screenshots.

## Minimum features

1. Patient and caretaker accounts with login, registration, and link codes (`accounts` module).
2. Manual and OCR-assisted blood pressure and blood glucose readings (`readings` and `ocr` modules).
3. Doctor web dashboard and 7/30/90-day health summary reports in Khmer and English (`reports` module).
4. Meter photo upload pipeline to S3 (`incoming/`) where Lambda validates file type and size before moving files to `photos/` or `rejected/`.

## Architecture now

![Team 4 AWS Architecture](images/01-architecture.png)

Users connect from the Flutter mobile app and React web portal through `team4-alb` inside `team4-vpc` (`10.0.0.0/16`). The ALB forwards HTTP traffic on port 3000 to two EC2 instances in `team4-asg` across private subnets `team4-app-a` and `team4-app-b`, while `team4-rds-pg` sits in private DB subnets `team4-db-a` and `team4-db-b`. Meter photos go to `team4-photos-<account_id>` under `incoming/`, trigger `team4-check-photo`, and log results to CloudWatch.

## AWS services

| Service | Resource Name | Purpose |
| --- | --- | --- |
| Amazon VPC | `team4-vpc` (`10.0.0.0/16`) | Isolates public, private app, and private DB tiers across 2 AZs |
| Application Load Balancer | `team4-alb` | Public HTTP entry point routing to `team4-tg` with `/api/v1/health` checks |
| Amazon EC2 + Auto Scaling | `team4-asg` (`t3.micro`, min 2, max 4) | Runs the containerized Node.js API and React web app in private subnets |
| Amazon RDS PostgreSQL | `team4-rds-pg` (`db.t3.micro`, PG 16) | Managed database in private subnets with automated backups |
| Amazon S3 | `team4-photos-<account_id>` | Stores meter photos in `incoming/`, `photos/`, and `rejected/` |
| AWS Lambda | `team4-check-photo` (Python 3.12) | Validates uploaded meter photos on `s3:ObjectCreated:Put` |
| Amazon CloudWatch | `/aws/lambda/team4-check-photo` | Collects Lambda execution logs and app telemetry |

## Evidence from AWS

I already tested `team4-check-photo` in AWS Learner Lab and verified the S3 trigger and CloudWatch logs in our Lambda prototype. Next, I will run `terraform apply` on the full stack and replace these placeholders with live AWS Console screenshots:

- `images/02-website.png` - Live app loaded through `team4-alb` DNS URL (`PENDING` capture after `terraform apply`)
- `images/03-health.png` - `curl` or browser check of `/api/v1/health` returning `200` (`PENDING` capture after `terraform apply`)
- `images/04-ec2-asg.png` - AWS Console showing `team4-asg` with 2 healthy instances in `team4-app-a` and `team4-app-b` (`PENDING` capture after `terraform apply`)
- `images/05-rds.png` - AWS Console showing `team4-rds-pg` available and `publicly_accessible = false` (`PENDING` capture after `terraform apply`)
- `images/06-s3-lambda.png` - AWS Console showing `team4-photos-<account_id>` and `team4-check-photo` trigger (`PENDING` capture after `terraform apply`)
- `images/07-security-groups.png` - AWS Console showing `team4-alb-sg`, `team4-app-sg`, and `team4-db-sg` rules (`PENDING` capture after `terraform apply`)

## Build steps

See [docs/network.md](../network.md) for the full subnet and security group layout, and [docs/build-steps.md](../build-steps.md) for the exact Terraform commands.

1. Set secrets in `infra/terraform/terraform.tfvars` (copied from `terraform.tfvars.example`).
2. Run `terraform init`, `terraform plan`, and `terraform apply` inside `infra/terraform/`.
3. Verify `terraform output health_check_url` returns HTTP `200` and test uploading a photo to `incoming/`.
4. Run `terraform destroy` at the end of the session.

## Cost and the Learner Lab

We stay under the `$50` AWS Learner Lab credit limit by using `t3.micro` EC2 instances, a single `db.t3.micro` Single-AZ RDS instance (`20 GB gp3`), one NAT Gateway instead of two, and S3 lifecycle expiration (`30 days`) on `rejected/`. We also run `terraform destroy` after every test session so nothing idles overnight.

## Security

- Secrets (`db_password`, `jwt_secret`, `*.tfvars`, `*.pem`, and Terraform state files) are excluded in `.gitignore` and never committed to Git.
- EC2 instances and RDS sit in private subnets with no public IP addresses on RDS (`publicly_accessible = false`).
- Security groups follow least privilege (`0.0.0.0/0` -> `team4-alb-sg` -> `team4-app-sg` -> `team4-db-sg`), and SSH port 22 is closed unless `ssh_cidr` is explicitly provided.
- We use `LabRole` and `LabInstanceProfile` as required by AWS Academy Learner Lab.

## Who did what

- **LOU CHUMDARARITH (`e20220360`)**: Created the architecture diagram (`01-architecture.png`), wrote the Terraform stack in `infra/terraform/`, wrote `docs/network.md`, `docs/build-steps.md`, and this report, and tested `team4-check-photo` in AWS (PR `#130`, PR `#124`).
- **PHOLL CHANPHAYUK (`e20220554`)**: Implemented the `accounts` auth API, web/mobile auth UI, and OpenAPI contract (PRs `#119`, `#121`, `#127`).
- **SARITH SEYLA (`e20221116`)**: Implemented the `readings` module for blood pressure and glucose tracking (PR `#122`).
- **SOPHEAP SOTHIPHAK (`e20221038`)**: Wrote the test plan and built the ML Kit glucose OCR prototype (PRs `#123`, `#128`, `#129`).

## Problems and blockers

- **Learner Lab IAM restriction**: AWS Learner Lab blocks creating custom IAM roles, so I configured Terraform to reuse the pre-created `LabRole` and `LabInstanceProfile`.
- **Local Terraform CLI**: Terraform was not installed on my laptop yet, so I need to run `brew install terraform` before executing `terraform apply` and taking screenshots `02` through `07`.

## Plan until the next report

1. Install Terraform locally, run `terraform apply` in AWS Learner Lab, and capture screenshots `02-website.png` through `07-security-groups.png`.
2. Switch the API runtime database connection from SQLite to PostgreSQL (`team4-rds-pg`) via Drizzle ORM so multi-instance EC2 servers share one database.
3. Add Amazon SES email verification and presigned S3 upload endpoints to the API.

## Risks

- **Learner Lab session timeout**: Lab sessions expire after 4 hours, so unfinished `terraform apply` runs or un-destroyed resources can leave partial state if we do not track them.
- **SQLite vs PostgreSQL**: Right now the container still boots with SQLite (`/data/ehealth.db`) per instance until we wire `DATABASE_URL` to `team4-rds-pg`.

## Questions

1. Should we keep `SEED_DEMO=true` enabled on the AWS deployment for grading, or disable it and create fresh demo accounts during the presentation?
2. For the S3 meter photo pipeline, is a presigned PUT URL from the Express API the preferred way for the Flutter app to upload to `incoming/`?
3. Do you want us to keep `terraform destroy` after every lab, or leave a minimal stack running during the final grading week?

---

### Before the leader sends

- [x] Architecture diagram updated and saved at `docs/progress/images/01-architecture.png`
- [x] Terraform infrastructure written under `infra/terraform/`
- [x] Network and build docs written at `docs/network.md` and `docs/build-steps.md`
- [ ] Run `terraform apply` in Learner Lab and capture `02-website.png` through `07-security-groups.png`
- [ ] Submit Progress Report 1 on `course.rathpisey.site`
