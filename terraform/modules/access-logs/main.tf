# 本番に届いた通信、VPC の中の通信、S3 のファイルの読み書きの記録を、1つのバケットに置く。
# 記録を探す手順は doc/開発フロー/監査手順.md の「本番の通信の記録を探す」にある。

locals {
  # WAF は、名前が aws-waf-logs- で始まるバケットにだけ記録を届ける
  bucket_name = "aws-waf-logs-${var.project_name}-access-logs"
  trail_name  = "${var.project_name}-s3-access"
  trail_arn   = "arn:aws:cloudtrail:${var.aws_region}:${var.aws_account_id}:trail/${local.trail_name}"
}

# Access Logs Bucket
resource "aws_s3_bucket" "access_logs" {
  bucket = local.bucket_name

  # 記録の入ったバケットも Terraform で消せるようにする
  force_destroy = true

  tags = {
    Name = local.bucket_name
  }
}

resource "aws_s3_bucket_versioning" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id
  versioning_configuration {
    status = "Disabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  rule {
    id     = "delete-old-logs"
    status = "Enabled"

    filter {}

    # 記録は、通信の日から90日以内に消す。記録が届くまでに最大1日かかり、S3 は消す日時を次の0時(世界標準時)に
    # 切り上げて最大1日遅らせるので、90日から2日を引く
    expiration {
      days = 88
    }
  }

  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# delivery.logs.amazonaws.com は、WAF、CloudFront、VPC の記録を届ける。WAF と CloudFront の記録は us-east-1 から届く。
# 許す文の Sid と条件は、AWS の資料の例に合わせる。足りない文があると、AWS がこのポリシーを書き換えるためである
resource "aws_s3_bucket_policy" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AWSLogDeliveryWrite"
        Effect = "Allow"
        Principal = {
          Service = "delivery.logs.amazonaws.com"
        }
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.access_logs.arn}/AWSLogs/${var.aws_account_id}/*"
        Condition = {
          StringEquals = {
            "s3:x-amz-acl"      = "bucket-owner-full-control"
            "aws:SourceAccount" = var.aws_account_id
          }
          ArnLike = {
            "aws:SourceArn" = [
              "arn:aws:logs:us-east-1:${var.aws_account_id}:*",
              "arn:aws:logs:${var.aws_region}:${var.aws_account_id}:*"
            ]
          }
        }
      },
      {
        Sid    = "AWSLogDeliveryAclCheck"
        Effect = "Allow"
        Principal = {
          Service = "delivery.logs.amazonaws.com"
        }
        Action   = "s3:GetBucketAcl"
        Resource = aws_s3_bucket.access_logs.arn
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = var.aws_account_id
          }
          ArnLike = {
            "aws:SourceArn" = [
              "arn:aws:logs:us-east-1:${var.aws_account_id}:*",
              "arn:aws:logs:${var.aws_region}:${var.aws_account_id}:*"
            ]
          }
        }
      },
      {
        Sid    = "AWSCloudTrailAclCheck20150319"
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action   = "s3:GetBucketAcl"
        Resource = aws_s3_bucket.access_logs.arn
        Condition = {
          StringEquals = {
            "aws:SourceArn" = local.trail_arn
          }
        }
      },
      {
        Sid    = "AWSCloudTrailWrite20150319"
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.access_logs.arn}/AWSLogs/${var.aws_account_id}/*"
        Condition = {
          StringEquals = {
            "s3:x-amz-acl"  = "bucket-owner-full-control"
            "aws:SourceArn" = local.trail_arn
          }
        }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.access_logs.arn,
          "${aws_s3_bucket.access_logs.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.access_logs]
}

# WAF が判定した要求の記録。記録に残さない値は、modules/waf の data_protection_config が伏せる
resource "aws_wafv2_web_acl_logging_configuration" "main" {
  provider = aws.us_east_1

  resource_arn            = var.waf_web_acl_arn
  log_destination_configs = [aws_s3_bucket.access_logs.arn]

  depends_on = [aws_s3_bucket_policy.access_logs]
}

# CloudFront に届いた要求の記録。記録の設定は us-east-1 にしか作れない
resource "aws_cloudwatch_log_delivery_source" "cloudfront" {
  provider = aws.us_east_1

  name         = "${var.project_name}-cloudfront"
  log_type     = "ACCESS_LOGS"
  resource_arn = var.cloudfront_distribution_arn
}

resource "aws_cloudwatch_log_delivery_destination" "cloudfront" {
  provider = aws.us_east_1

  name          = "${var.project_name}-cloudfront-s3"
  output_format = "json"

  delivery_destination_configuration {
    destination_resource_arn = aws_s3_bucket.access_logs.arn
  }

  depends_on = [aws_s3_bucket_policy.access_logs]
}

resource "aws_cloudwatch_log_delivery" "cloudfront" {
  provider = aws.us_east_1

  delivery_source_name     = aws_cloudwatch_log_delivery_source.cloudfront.name
  delivery_destination_arn = aws_cloudwatch_log_delivery_destination.cloudfront.arn

  # cs(Cookie)、cs-uri-query、cs(Referer) は入れない。Cookie の値と、URL の ? から後ろの値が記録に残るためである
  record_fields = [
    "date",
    "time",
    "c-ip",
    "c-port",
    "c-country",
    "asn",
    "x-forwarded-for",
    "cs-method",
    "cs-protocol",
    "cs-protocol-version",
    "ssl-protocol",
    "x-host-header",
    "cs-uri-stem",
    "cs(User-Agent)",
    "cs-bytes",
    "sc-status",
    "sc-bytes",
    "time-taken",
    "x-edge-location",
    "x-edge-result-type",
    "x-edge-detailed-result-type",
    "x-edge-request-id"
  ]

  # AWS が、前に AWSLogs/<アカウントID>/CloudFront/ を付ける
  s3_delivery_configuration {
    suffix_path = "{yyyy}/{MM}/{dd}"
  }
}

# VPC の中を流れた通信の記録(通した通信と断った通信)
resource "aws_flow_log" "vpc" {
  vpc_id               = var.vpc_id
  traffic_type         = "ALL"
  log_destination_type = "s3"
  log_destination      = aws_s3_bucket.access_logs.arn

  tags = {
    Name = "${var.project_name}-vpc-flow-log"
  }

  depends_on = [aws_s3_bucket_policy.access_logs]
}

# S3 のファイルを、いつ、どのロールが読み書きしたかの記録
resource "aws_cloudtrail" "s3_access" {
  name                       = local.trail_name
  s3_bucket_name             = aws_s3_bucket.access_logs.id
  is_multi_region_trail      = true
  enable_log_file_validation = true

  advanced_event_selector {
    name = "S3 object reads and writes"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }

    # 最後の / が無いと、名前の始まりが同じ別のバケットも記録する
    field_selector {
      field       = "resources.ARN"
      starts_with = [for arn in var.watched_bucket_arns : "${arn}/"]
    }
  }

  tags = {
    Name = local.trail_name
  }

  depends_on = [aws_s3_bucket_policy.access_logs]
}
