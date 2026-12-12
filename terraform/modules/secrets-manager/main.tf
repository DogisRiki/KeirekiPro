# Random password for RDS (ephemeral: never stored in the state or plan files)
# A new value is generated on every run, but it is only sent to AWS when secret_versions.rds changes
ephemeral "random_password" "rds" {
  length  = 32
  special = false
}

# Random password for Redis (aws_elasticache_user has no write-only argument in AWS provider 5.x, so the value must stay stable across runs)
resource "random_password" "redis" {
  length  = 32
  special = false

  keepers = {
    secret_version = var.secret_versions.redis
  }
}

# Random value for ALB Origin Verify header (the ALB listener rule and CloudFront have no write-only argument, so the value must stay stable across runs)
resource "random_password" "alb_origin_verify" {
  length  = 64
  special = false

  keepers = {
    secret_version = var.secret_versions.alb_origin_verify
  }
}

# RDS Secret
resource "aws_secretsmanager_secret" "rds" {
  name                    = "${var.project_name}/rds"
  description             = "RDS database connection information"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/rds"
  }
}

# Redis Secret
resource "aws_secretsmanager_secret" "redis" {
  name                    = "${var.project_name}/redis"
  description             = "ElastiCache Redis connection information"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/redis"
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

# Google OAuth Secret
resource "aws_secretsmanager_secret" "google_oauth" {
  name                    = "${var.project_name}/oidc/google"
  description             = "Google OAuth client credentials"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/oidc/google"
  }
}

resource "aws_secretsmanager_secret_version" "google_oauth" {
  secret_id = aws_secretsmanager_secret.google_oauth.id
  secret_string_wo = jsonencode({
    client_id     = var.google_oauth_client_id
    client_secret = var.google_oauth_client_secret
  })
  secret_string_wo_version = var.secret_versions.google_oauth
}

# GitHub OAuth Secret
resource "aws_secretsmanager_secret" "github_oauth" {
  name                    = "${var.project_name}/oidc/github"
  description             = "GitHub OAuth client credentials"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/oidc/github"
  }
}

resource "aws_secretsmanager_secret_version" "github_oauth" {
  secret_id = aws_secretsmanager_secret.github_oauth.id
  secret_string_wo = jsonencode({
    client_id     = var.github_oauth_client_id
    client_secret = var.github_oauth_client_secret
  })
  secret_string_wo_version = var.secret_versions.github_oauth
}

# ALB Origin Verify Secret
resource "aws_secretsmanager_secret" "alb_origin_verify" {
  name                    = "${var.project_name}/alb-origin-verify"
  description             = "ALB direct access prevention header value"
  recovery_window_in_days = 7

  tags = {
    Name = "${var.project_name}/alb-origin-verify"
  }
}

resource "aws_secretsmanager_secret_version" "alb_origin_verify" {
  secret_id = aws_secretsmanager_secret.alb_origin_verify.id
  secret_string_wo = jsonencode({
    headerValue = random_password.alb_origin_verify.result
  })
  secret_string_wo_version = var.secret_versions.alb_origin_verify
}
