# Random password for RDS (ephemeral: never stored in the state or plan files)
# A new value is generated on every run, but it is only sent to AWS when secret_versions.rds changes
ephemeral "random_password" "rds" {
  length  = 32
  special = false
}

# Random password for the application database user (ephemeral: never stored in the state or plan files)
# A new value is generated on every run, but it is only sent to AWS when secret_versions.rds_app changes
ephemeral "random_password" "rds_app" {
  length  = 32
  special = false
}

# Random value for ALB Origin Verify header (the ALB listener rule and CloudFront have no write-only argument, so the value must stay stable across runs)
resource "random_password" "alb_origin_verify" {
  length  = 64
  special = false

  keepers = {
    secret_version = var.secret_versions.alb_origin_verify
  }
}

# RDS Secret (master user; read only by the migration container)
resource "aws_secretsmanager_secret" "rds" {
  name                    = "${var.project_name}/rds"
  description             = "RDS master user connection information for migrations"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/rds"
  }
}

# RDS Application User Secret (read by the application)
resource "aws_secretsmanager_secret" "rds_app" {
  name                    = "${var.project_name}/rds-app"
  description             = "RDS application user connection information"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/rds-app"
  }
}

# JWT Secret
resource "aws_secretsmanager_secret" "jwt" {
  name                    = "${var.project_name}/jwt"
  description             = "JWT signing key"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/jwt"
  }
}

resource "aws_secretsmanager_secret_version" "jwt" {
  secret_id = aws_secretsmanager_secret.jwt.id
  secret_string_wo = jsonencode({
    "jwt-secret" = var.jwt_secret
  })
  secret_string_wo_version = var.secret_versions.jwt
}

# OIDC Secret (Google and GitHub OAuth client credentials in one secret)
resource "aws_secretsmanager_secret" "oidc" {
  name                    = "${var.project_name}/oidc"
  description             = "Google and GitHub OAuth client credentials"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/oidc"
  }
}

resource "aws_secretsmanager_secret_version" "oidc" {
  secret_id = aws_secretsmanager_secret.oidc.id
  secret_string_wo = jsonencode({
    google_client_id     = var.google_oauth_client_id
    google_client_secret = var.google_oauth_client_secret
    github_client_id     = var.github_oauth_client_id
    github_client_secret = var.github_oauth_client_secret
  })
  secret_string_wo_version = var.secret_versions.oidc
}
