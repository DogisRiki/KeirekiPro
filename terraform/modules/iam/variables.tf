variable "project_name" {
  description = "Project name"
  type        = string
}

variable "aws_account_id" {
  description = "AWS account ID"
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
