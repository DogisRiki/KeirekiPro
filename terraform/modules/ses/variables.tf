variable "project_name" {
  description = "Project name"
  type        = string
}

variable "alert_sns_topic_arn" {
  description = "SNS topic ARN notified when messages remain in the dead-letter queue"
  type        = string
}
