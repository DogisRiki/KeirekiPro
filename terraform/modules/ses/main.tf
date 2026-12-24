resource "aws_ses_configuration_set" "main" {
  name = "${var.project_name}-config-set"

  reputation_metrics_enabled = false
  sending_enabled            = true
}

# SES の送った結果を送り先にする EventBridge の既定のバス(SES が送れるのは既定のバスだけ)
data "aws_cloudwatch_event_bus" "default" {
  name = "default"
}

resource "aws_sesv2_configuration_set_event_destination" "eventbridge" {
  configuration_set_name = aws_ses_configuration_set.main.name
  event_destination_name = "eventbridge"

  event_destination {
    enabled              = true
    matching_event_types = ["DELIVERY", "BOUNCE", "REJECT"]

    event_bridge_destination {
      event_bus_arn = data.aws_cloudwatch_event_bus.default.arn
    }
  }
}

# アプリが5回受け取っても消せなかった、メールの結果と、問い合わせのメールの知らせ(modules/contact-mail)を置くキュー。
# 警報の料金が増えないように、2つで1つのキューと警報を使う
resource "aws_sqs_queue" "ses_events_dlq" {
  name                      = "${var.project_name}-ses-events-dlq"
  sqs_managed_sse_enabled   = true
  message_retention_seconds = 1209600

  tags = {
    Name = "${var.project_name}-ses-events-dlq"
  }
}

resource "aws_sqs_queue" "ses_events" {
  name                       = "${var.project_name}-ses-events"
  sqs_managed_sse_enabled    = true
  message_retention_seconds  = 1209600
  receive_wait_time_seconds  = 20
  visibility_timeout_seconds = 30

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.ses_events_dlq.arn
    maxReceiveCount     = 5
  })

  tags = {
    Name = "${var.project_name}-ses-events"
  }
}

# 管理者のメールの宛先の ID のタグ kp_recipient_id が付いた結果だけをキューに入れる
resource "aws_cloudwatch_event_rule" "ses_events" {
  name           = "${var.project_name}-ses-events"
  description    = "SES events of admin announcement mails"
  event_bus_name = data.aws_cloudwatch_event_bus.default.name

  event_pattern = jsonencode({
    source = ["aws.ses"]
    detail = {
      mail = {
        tags = {
          kp_recipient_id = [{ exists = true }]
        }
      }
    }
  })

  tags = {
    Name = "${var.project_name}-ses-events"
  }
}

resource "aws_cloudwatch_event_target" "ses_events" {
  rule           = aws_cloudwatch_event_rule.ses_events.name
  event_bus_name = data.aws_cloudwatch_event_bus.default.name
  target_id      = "ses-events-queue"
  arn            = aws_sqs_queue.ses_events.arn
}

resource "aws_sqs_queue_policy" "ses_events" {
  queue_url = aws_sqs_queue.ses_events.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowEventBridgeRule"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = "sqs:SendMessage"
        Resource  = aws_sqs_queue.ses_events.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = aws_cloudwatch_event_rule.ses_events.arn
          }
        }
      }
    ]
  })
}

resource "aws_cloudwatch_metric_alarm" "ses_events_dlq" {
  alarm_name          = "${var.project_name}-ses-events-dlq"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  # 増えた件数を見る。残っている件数を見ると、前の失敗が残っている間は警報が出たままになり、次の失敗を知らせない。
  # 最新の値は遅れて届くことがあり、その間は FILL の0で計算されるので、3つの期間のどれか1つで増えていれば警報を出す
  evaluation_periods  = 3
  datapoints_to_alarm = 1
  threshold           = 1
  alarm_description   = "SES events could not be applied to announcement recipients, or contact mail could not be forwarded"
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "added"
    expression  = "DIFF(FILL(visible, 0))"
    label       = "Messages added to the dead-letter queue"
    return_data = true
  }

  metric_query {
    id = "visible"

    metric {
      metric_name = "ApproximateNumberOfMessagesVisible"
      namespace   = "AWS/SQS"
      period      = 300
      stat        = "Maximum"

      dimensions = {
        QueueName = aws_sqs_queue.ses_events_dlq.name
      }
    }
  }

  alarm_actions = [var.alert_sns_topic_arn]

  tags = {
    Name = "${var.project_name}-ses-events-dlq"
  }
}
