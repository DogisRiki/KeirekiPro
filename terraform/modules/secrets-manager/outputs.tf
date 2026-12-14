output "rds_secret_arn" {
  description = "RDS secret ARN"
  value       = aws_secretsmanager_secret.rds.arn
}

output "rds_secret_id" {
  description = "RDS secret ID"
  value       = aws_secretsmanager_secret.rds.id
}

output "rds_app_secret_arn" {
  description = "RDS application user secret ARN"
  value       = aws_secretsmanager_secret.rds_app.arn
}

output "rds_app_secret_id" {
  description = "RDS application user secret ID"
  value       = aws_secretsmanager_secret.rds_app.id
}

output "jwt_secret_arn" {
  description = "JWT secret ARN"
  value       = aws_secretsmanager_secret.jwt.arn
}

output "oidc_secret_arn" {
  description = "Google and GitHub OAuth secret ARN"
  value       = aws_secretsmanager_secret.oidc.arn
}

output "alb_origin_verify_header_value" {
  description = "ALB Origin Verify header value"
  value       = random_password.alb_origin_verify.result
  sensitive   = true
}

output "rds_password" {
  description = "RDS password"
  value       = ephemeral.random_password.rds.result
  sensitive   = true
  ephemeral   = true
}

output "rds_app_password" {
  description = "RDS application user password"
  value       = ephemeral.random_password.rds_app.result
  sensitive   = true
  ephemeral   = true
}

output "all_secret_arns" {
  description = "List of all secret ARNs"
  value = [
    aws_secretsmanager_secret.rds.arn,
    aws_secretsmanager_secret.rds_app.arn,
    aws_secretsmanager_secret.jwt.arn,
    aws_secretsmanager_secret.oidc.arn
  ]
}
