# Off-site copy of the motionEye pictures from pi2 (the indoor camera
# incam0's motion events). pi2 uploads new pictures every 15 minutes with
# rclone (gonf task motioneye_upload in ~/git/conf); S3 expires them after
# 30 days, so the bucket holds a rolling month and needs no cleanup client.
#
# The upload user can write and read but not delete: a compromised pi2 must
# not be able to wipe the archive. Expiry is the only way objects leave.

terraform {
  backend "s3" {
    bucket  = "org-buetow-tfstate"
    key     = "s3-org-buetow-motioneye/terraform.tfstate"
    region  = "eu-central-1"
    encrypt = true
  }
}

provider "aws" {
  region = "eu-central-1"
}

resource "aws_s3_bucket" "motioneye_bucket" {
  bucket = "org-buetow-motioneye"
}

# Camera pictures are private: no ACL or bucket policy may make them public.
resource "aws_s3_bucket_public_access_block" "motioneye_bucket" {
  bucket = aws_s3_bucket.motioneye_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# S3 evaluates lifecycle rules once a day, so an object goes 30 to 32 days
# after upload. Multipart uploads an interrupted rclone run leaves behind are
# invisible to listings but billed; drop them after a day.
resource "aws_s3_bucket_lifecycle_configuration" "motioneye_bucket" {
  bucket = aws_s3_bucket.motioneye_bucket.id

  rule {
    id     = "expire-after-30-days"
    status = "Enabled"

    filter {}

    expiration {
      days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

resource "aws_iam_user" "motioneye_iam_user" {
  name = "org-buetow-motioneye-user"
}

# The secret lands in the state (encrypted bucket org-buetow-tfstate), as for
# the backup module; read it with terraform output -raw secret_access_key.
resource "aws_iam_access_key" "motioneye_iam_user_key" {
  user = aws_iam_user.motioneye_iam_user.name
}

# Exactly what rclone copy needs: ListBucket to see what is already there,
# GetObject for HEAD and checksums, PutObject to upload. Deliberately no
# s3:DeleteObject (see the top of the file) and no s3:CreateBucket (rclone
# runs with no_check_bucket).
resource "aws_iam_user_policy" "motioneye_iam_user_policy" {
  name = "motioneye-iam-user-policy"
  user = aws_iam_user.motioneye_iam_user.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action   = ["s3:ListBucket"]
        Effect   = "Allow"
        Resource = [aws_s3_bucket.motioneye_bucket.arn]
      },
      {
        Action   = ["s3:PutObject", "s3:GetObject"]
        Effect   = "Allow"
        Resource = ["${aws_s3_bucket.motioneye_bucket.arn}/*"]
      }
    ]
  })
}

output "bucket" {
  value = aws_s3_bucket.motioneye_bucket.id
}

output "access_key_id" {
  value     = aws_iam_access_key.motioneye_iam_user_key.id
  sensitive = true
}

output "secret_access_key" {
  value     = aws_iam_access_key.motioneye_iam_user_key.secret
  sensitive = true
}
