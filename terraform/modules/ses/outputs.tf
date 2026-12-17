output "configuration_set_name" {
  description = "SES configuration set name"
  value       = aws_ses_configuration_set.main.name
}

output "ses_events_queue_arn" {
  description = "ARN of the SQS queue that receives SES events"
  value       = aws_sqs_queue.ses_events.arn
}
