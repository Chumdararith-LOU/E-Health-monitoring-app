output "alb_url" {
  description = "Public HTTP URL of the Application Load Balancer"
  value       = "http://${aws_lb.alb.dns_name}"
}

output "health_check_url" {
  description = "Health check endpoint URL"
  value       = "http://${aws_lb.alb.dns_name}/api/v1/health"
}

output "s3_bucket_name" {
  description = "S3 bucket name for incoming, accepted, and rejected photos"
  value       = aws_s3_bucket.photos.id
}

output "lambda_function_name" {
  description = "Lambda function name that checks uploaded photos"
  value       = aws_lambda_function.check_photo.function_name
}

output "rds_endpoint" {
  description = "Private RDS PostgreSQL endpoint"
  value       = aws_db_instance.pg.endpoint
}

output "vpc_id" {
  description = "ID of team4-vpc"
  value       = aws_vpc.main.id
}
