# Team 4 AWS Build Steps (`infra/terraform`)

This guide shows how I deploy and tear down Team 4's AWS stack in `us-east-1` using Terraform.

## 1. Install Terraform (macOS)

```bash
brew install terraform
```

Check that Terraform and AWS credentials work:

```bash
terraform version
aws sts get-caller-identity --region us-east-1
```

## 2. Create `terraform.tfvars`

Move into `infra/terraform` and copy the example file:

```bash
cd infra/terraform
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` and set real values for `db_password` and `jwt_secret`. Do not commit `terraform.tfvars` to Git because it is listed in `.gitignore`.

## 3. Initialize, Plan, and Apply

```bash
terraform init
terraform plan
terraform apply
```

Type `yes` when Terraform asks to create the resources. RDS PostgreSQL (`team4-rds-pg`) usually takes about 5 to 8 minutes to finish creating, and the EC2 instances take a couple of minutes to build the Docker image and pass the ALB health check.

## 4. Verify the Running Stack

Print the Terraform outputs:

```bash
terraform output
```

Test the live ALB health endpoint:

```bash
curl -i "$(terraform output -raw health_check_url)"
```

Expected response is HTTP `200` with `{"status":"ok"}`.

Test the S3 + Lambda photo check pipeline:

```bash
BUCKET=$(terraform output -raw s3_bucket_name)
aws s3 cp ../../lambda/team4-check-photo/test_photo.png "s3://$BUCKET/incoming/test_photo.png" --region us-east-1
aws s3 ls "s3://$BUCKET/photos/" --region us-east-1
```

## 5. Teardown After Testing

Always destroy the stack when the lab session ends so we stay under the `$50` Learner Lab budget:

```bash
terraform destroy
```

Type `yes` to remove the ASG, ALB, EC2 instances, NAT Gateway, RDS instance, Lambda function, S3 bucket, and VPC.
