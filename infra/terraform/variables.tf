variable "aws_region" {
  description = "AWS region for Team 4 infrastructure"
  type        = string
  default     = "us-east-1"
}

variable "key_name" {
  description = "Existing EC2 key pair name in AWS Learner Lab"
  type        = string
  default     = "vockey"
}

variable "repo_url" {
  description = "Git repository URL cloned onto EC2 app instances"
  type        = string
  default     = "https://github.com/Chumdararith-LOU/E-Health-monitoring-app.git"
}

variable "repo_branch" {
  description = "Git branch deployed onto EC2 app instances"
  type        = string
  default     = "main"
}

variable "instance_type" {
  description = "EC2 instance type for the app Auto Scaling Group"
  type        = string
  default     = "t3.micro"
}

variable "db_instance_class" {
  description = "RDS PostgreSQL instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "db_username" {
  description = "Master username for RDS PostgreSQL"
  type        = string
  default     = "ehealth_admin"
}

variable "db_password" {
  description = "Master password for RDS PostgreSQL (set in terraform.tfvars, never commit)"
  type        = string
  sensitive   = true
}

variable "jwt_secret" {
  description = "JWT signing secret for the API container (set in terraform.tfvars, never commit)"
  type        = string
  sensitive   = true
}

variable "ssh_cidr" {
  description = "Optional CIDR allowed for SSH (port 22) to app instances; leave empty to disable SSH"
  type        = string
  default     = ""
}
