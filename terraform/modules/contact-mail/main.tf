locals {
  rule_set_name = "${var.project_name}-inbound"
  rule_name     = "${var.project_name}-contact-mail"
}

resource "aws_route53_record" "mx" {
  zone_id = var.zone_id
  name    = var.domain_name
  type    = "MX"
  ttl     = 3600
  records = ["10 inbound-smtp.${var.aws_region}.amazonaws.com"]
}

resource "aws_ses_receipt_rule_set" "main" {
  rule_set_name = local.rule_set_name
}

resource "aws_ses_active_receipt_rule_set" "main" {
  rule_set_name = aws_ses_receipt_rule_set.main.rule_set_name
}

resource "aws_ses_receipt_rule" "contact_mail" {
  name          = local.rule_name
  rule_set_name = aws_ses_receipt_rule_set.main.rule_set_name
  recipients    = [var.contact_address]
  enabled       = true
  scan_enabled  = true

  s3_action {
    bucket_name       = var.bucket_name
    object_key_prefix = var.object_key_prefix
    position          = 1
  }
}

resource "aws_sqs_queue" "contact_mail" {
  name                      = "${var.project_name}-contact-mail"
  sqs_managed_sse_enabled   = true
  message_retention_seconds = 1209600
  receive_wait_time_seconds = 20
  # backend が1通の転送を待つ60秒より長くする。短いと、転送の途中で同じメールをもう一度受け取り、2通送ってしまう
  visibility_timeout_seconds = 300

  redrive_policy = jsonencode({
    deadLetterTargetArn = var.dead_letter_queue_arn
    maxReceiveCount     = 5
  })

  tags = {
    Name = "${var.project_name}-contact-mail"
  }
}

resource "aws_sqs_queue_policy" "contact_mail" {
  queue_url = aws_sqs_queue.contact_mail.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowStorageBucket"
        Effect    = "Allow"
        Principal = { Service = "s3.amazonaws.com" }
        Action    = "sqs:SendMessage"
        Resource  = aws_sqs_queue.contact_mail.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = var.bucket_arn
          }
          StringEquals = {
            "aws:SourceAccount" = var.aws_account_id
          }
        }
      }
    ]
  })
}

resource "aws_s3_bucket_notification" "contact_mail" {
  bucket = var.bucket_name

  queue {
    queue_arn     = aws_sqs_queue.contact_mail.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = var.object_key_prefix
  }

  # S3 は、設定を作るときに、キューに送れるかを確かめる
  depends_on = [aws_sqs_queue_policy.contact_mail]
}
