variable "project_name" {
  description = "Project name"
  type        = string
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs"
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group ID for RDS"
  type        = string
}

variable "db_password" {
  description = "Database password"
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "db_password_version" {
  description = "Version number of the database password. Increment it to set a new password"
  type        = number
}

variable "deletion_protection" {
  description = "Protect the resources of this module and their data from deletion. Set to false only when shutting down the service"
  type        = bool
}
