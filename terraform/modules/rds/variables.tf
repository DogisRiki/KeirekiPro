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
