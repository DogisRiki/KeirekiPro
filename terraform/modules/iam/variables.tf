variable "project_name" {
  description = "Project name"
  type        = string
}

variable "s3_storage_bucket_arn" {
  description = "S3 storage bucket ARN"
  type        = string
}

variable "redis_cache_arn" {
  description = "ElastiCache Serverless cache ARN"
  type        = string
}

variable "redis_user_arn" {
  description = "ElastiCache RBAC user ARN for the application"
  type        = string
}

variable "rds_secret_arn" {
  description = "RDS master user secret ARN injected into the migration container"
  type        = string
}

variable "app_secret_arns" {
  description = "ARNs of the secrets the application reads"
  type        = list(string)
}

variable "ses_events_queue_arn" {
  description = "ARN of the SQS queue that receives SES events"
  type        = string
}

variable "contact_mail_queue_arn" {
  description = "ARN of the SQS queue that receives notices of stored contact mail"
  type        = string
}
