variable "project_name" {
  description = "Project name"
  type        = string
}

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "aws_account_id" {
  description = "AWS account ID"
  type        = string
}

variable "zone_id" {
  description = "Route 53 hosted zone ID"
  type        = string
}

variable "domain_name" {
  description = "Domain name that receives mail"
  type        = string
}

variable "contact_address" {
  description = "Contact email address whose mail is stored"
  type        = string
}

variable "bucket_name" {
  description = "Name of the bucket that stores received mail. The bucket policy must already allow SES to write"
  type        = string
}

variable "bucket_arn" {
  description = "ARN of the bucket that stores received mail"
  type        = string
}

variable "object_key_prefix" {
  description = "Key prefix of the stored mail"
  type        = string
}

variable "dead_letter_queue_arn" {
  description = "ARN of the SQS queue that receives notices the application failed to handle"
  type        = string
}
