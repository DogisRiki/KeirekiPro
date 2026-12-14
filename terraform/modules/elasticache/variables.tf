variable "project_name" {
  description = "Project name"
  type        = string
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs"
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group ID for Redis"
  type        = string
}

variable "app_user_password" {
  description = "Password of the RBAC user for the application"
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "app_user_password_version" {
  description = "Version number of the RBAC user password. Increment it to set a new password"
  type        = number
}
