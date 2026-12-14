variable "project_name" {
  description = "Project name"
  type        = string
}

variable "jwt_secret" {
  description = "JWT signing key"
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "google_oauth_client_id" {
  description = "Google OAuth client ID"
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "google_oauth_client_secret" {
  description = "Google OAuth client secret"
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "github_oauth_client_id" {
  description = "GitHub OAuth client ID"
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "github_oauth_client_secret" {
  description = "GitHub OAuth client secret"
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "secret_versions" {
  description = "Version number of each secret. Increment a number to send a new value to AWS"
  type = object({
    rds               = number
    redis             = number
    jwt               = number
    google_oauth      = number
    github_oauth      = number
    oidc              = number
    alb_origin_verify = number
  })
}
