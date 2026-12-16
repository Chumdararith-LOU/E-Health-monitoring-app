# Team 4 Network Layout (`team4-vpc`)

I set up one VPC (`team4-vpc`, `10.0.0.0/16`) in `us-east-1` across two Availability Zones (`us-east-1a` and `us-east-1b`). Everything is tagged `Project = team4` so our team can track resources easily in the AWS Learner Lab.

## Subnets

| Subnet | CIDR | Availability Zone | Tier | Purpose |
| --- | --- | --- | --- | --- |
| `team4-pub-a` | `10.0.1.0/24` | `us-east-1a` | Public | Holds `team4-alb` and `team4-nat-gw` |
| `team4-pub-b` | `10.0.2.0/24` | `us-east-1b` | Public | Second public AZ for `team4-alb` |
| `team4-app-a` | `10.0.11.0/24` | `us-east-1a` | Private App | Runs EC2 app instances in `team4-asg` |
| `team4-app-b` | `10.0.12.0/24` | `us-east-1b` | Private App | Second private AZ for `team4-asg` |
| `team4-db-a` | `10.0.21.0/24` | `us-east-1a` | Private DB | Primary AZ for `team4-rds-pg` |
| `team4-db-b` | `10.0.22.0/24` | `us-east-1b` | Private DB | Second AZ required by `team4-db-subnets` |

## Routing

- Public subnets (`team4-pub-a`, `team4-pub-b`) use `team4-public-rt`, which sends `0.0.0.0/0` to `team4-igw`.
- Private app subnets (`team4-app-a`, `team4-app-b`) use `team4-private-app-rt`, which sends `0.0.0.0/0` to `team4-nat-gw` so instances can pull packages and Docker images without having public IPs.
- Private DB subnets (`team4-db-a`, `team4-db-b`) use `team4-private-db-rt` with local VPC routing only and no internet route.

## Security Group Chain

Traffic flows step by step through three security groups:

`0.0.0.0/0` (HTTP port 80) -> `team4-alb-sg` -> `team4-app-sg` (TCP port 3000) -> `team4-db-sg` (TCP port 5432)

- `team4-alb-sg` accepts port 80 from `0.0.0.0/0`.
- `team4-app-sg` accepts port 3000 only from `team4-alb-sg`. SSH port 22 is closed by default and only opens if `ssh_cidr` is set in `terraform.tfvars`.
- `team4-db-sg` accepts port 5432 only from `team4-app-sg`. `team4-rds-pg` also sets `publicly_accessible = false`.

## End-of-Session Shutdown

When I finish testing in the AWS Learner Lab, I tear down the stack with `terraform destroy` so the NAT Gateway, ALB, EC2 instances, and RDS instance do not burn through our `$50` credit budget.
