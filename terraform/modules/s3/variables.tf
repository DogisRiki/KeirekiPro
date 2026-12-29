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

variable "deletion_protection" {
  description = "Protect the resources of this module and their data from deletion. Set to false only when shutting down the service"
  type        = bool
}
