variable "project_name" {
  description = "Project name"
  type        = string
}

variable "aws_account_id" {
  description = "AWS account ID"
  type        = string
}

variable "contact_mail_prefix" {
  description = "Key prefix of received contact mail in the storage bucket"
  type        = string
}
