output "configuration_set_name" {
  description = "SES configuration set name"
  value       = aws_ses_configuration_set.main.name
}

output "ses_events_queue_arn" {
  description = "ARN of the SQS queue that receives SES events"
  value       = aws_sqs_queue.ses_events.arn
}

output "dead_letter_queue_arn" {
  description = "ARN of the SQS queue that receives messages the application failed to handle"
  value       = aws_sqs_queue.ses_events_dlq.arn
}
