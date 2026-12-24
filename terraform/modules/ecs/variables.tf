variable "project_name" {
  description = "Project name"
  type        = string
}

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "public_subnet_ids" {
  description = "List of public subnet IDs"
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group ID for ECS"
  type        = string
}

variable "task_execution_role_arn" {
  description = "ECS task execution role ARN"
  type        = string
}

variable "task_role_arn" {
  description = "ECS task role ARN"
  type        = string
}

variable "target_group_arn" {
  description = "ALB target group ARN"
  type        = string
}

variable "log_group_name" {
  description = "CloudWatch Logs log group name"
  type        = string
}

variable "ecr_repository_url" {
  description = "ECR repository URL"
  type        = string
}

variable "redis_host" {
  description = "ElastiCache Serverless endpoint address"
  type        = string
}

variable "redis_port" {
  description = "ElastiCache Serverless endpoint port"
  type        = number
}

variable "redis_username" {
  description = "ElastiCache RBAC user name for the application"
  type        = string
}

variable "redis_cache_name" {
  description = "ElastiCache Serverless cache name"
  type        = string
}

variable "rds_secret_arn" {
  description = "RDS master user secret ARN injected into the migration container"
  type        = string
}

variable "contact_mail_queue_name" {
  description = "Name of the SQS queue that receives notices of stored contact mail"
  type        = string
}

variable "contact_mail_forward_to" {
  description = "Email address that contact mail is forwarded to"
  type        = string
  sensitive   = true
}
