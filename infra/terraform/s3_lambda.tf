locals {
  photos_bucket_name = "team4-photos-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket" "photos" {
  bucket        = local.photos_bucket_name
  force_destroy = true

  tags = {
    Name = local.photos_bucket_name
  }
}

resource "aws_s3_bucket_public_access_block" "photos" {
  bucket = aws_s3_bucket.photos.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "photos" {
  bucket = aws_s3_bucket.photos.id

  rule {
    id     = "expire-rejected-uploads"
    status = "Enabled"

    filter {
      prefix = "rejected/"
    }

    expiration {
      days = 30
    }
  }
}

# Create empty folder markers so incoming/, photos/, and rejected/ show up cleanly in S3 Console
resource "aws_s3_object" "prefix_incoming" {
  bucket = aws_s3_bucket.photos.id
  key    = "incoming/"
}

resource "aws_s3_object" "prefix_photos" {
  bucket = aws_s3_bucket.photos.id
  key    = "photos/"
}

resource "aws_s3_object" "prefix_rejected" {
  bucket = aws_s3_bucket.photos.id
  key    = "rejected/"
}

data "archive_file" "check_photo" {
  type        = "zip"
  source_file = "${path.module}/../../lambda/team4-check-photo/lambda_function.py"
  output_path = "${path.module}/.build/team4-check-photo.zip"
}

resource "aws_lambda_function" "check_photo" {
  function_name    = "team4-check-photo"
  role             = data.aws_iam_role.lab_role.arn
  runtime          = "python3.12"
  handler          = "lambda_function.lambda_handler"
  filename         = data.archive_file.check_photo.output_path
  source_code_hash = data.archive_file.check_photo.output_base64sha256
  memory_size      = 128
  timeout          = 10

  tags = {
    Name = "team4-check-photo"
  }
}

resource "aws_lambda_permission" "allow_s3" {
  statement_id  = "AllowExecutionFromS3"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.check_photo.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.photos.arn
}

resource "aws_s3_bucket_notification" "photos" {
  bucket = aws_s3_bucket.photos.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.check_photo.arn
    events              = ["s3:ObjectCreated:Put"]
    filter_prefix       = "incoming/"
  }

  depends_on = [aws_lambda_permission.allow_s3]
}
