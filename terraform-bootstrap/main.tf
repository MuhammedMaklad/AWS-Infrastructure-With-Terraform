data "aws_caller_identity" "current_user" {}
resource "aws_s3_bucket" "state" {
  bucket = "tf-state-${data.aws_caller_identity.current_user.account_id}-us-east-1"

  // Comment for dev only
  # lifecycle {
  #   prevent_destroy = true
  # }
}
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  ignore_public_acls      = true
  block_public_acls       = true
  block_public_policy     = true
  restrict_public_buckets = true
}

output "bucket" {
  value = aws_s3_bucket.state.bucket
}
