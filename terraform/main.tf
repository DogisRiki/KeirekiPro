provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

# Provider for us-east-1 (CloudFront ACM certificate)
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

  default_tags {
    tags = local.common_tags
  }
}

data "aws_caller_identity" "current" {}

# Data source for Route 53 hosted zone (created manually)
data "aws_route53_zone" "main" {
  name         = var.domain_name
  private_zone = false
}

module "vpc" {
  source = "./modules/vpc"

  project_name         = var.project_name
  vpc_cidr             = "10.0.0.0/16"
  public_subnet_cidrs  = ["10.0.1.0/24", "10.0.2.0/24"]
  private_subnet_cidrs = ["10.0.11.0/24", "10.0.12.0/24"]
  availability_zones   = ["ap-northeast-1a", "ap-northeast-1c"]
}

# S3 Module (created early, bucket policies applied after CloudFront)
module "s3" {
  source = "./modules/s3"

  project_name        = var.project_name
  aws_account_id      = data.aws_caller_identity.current.account_id
  contact_mail_prefix = local.contact_mail_prefix
  deletion_protection = var.deletion_protection
}

module "secrets_manager" {
  source = "./modules/secrets-manager"

  project_name               = var.project_name
  jwt_secret                 = var.jwt_secret
  google_oauth_client_id     = var.google_oauth_client_id
  google_oauth_client_secret = var.google_oauth_client_secret
  github_oauth_client_id     = var.github_oauth_client_id
  github_oauth_client_secret = var.github_oauth_client_secret
  secret_versions            = var.secret_versions
}

module "rds" {
  source = "./modules/rds"

  project_name        = var.project_name
  private_subnet_ids  = module.vpc.private_subnet_ids
  security_group_id   = module.vpc.rds_security_group_id
  db_password         = module.secrets_manager.rds_password
  db_password_version = var.secret_versions.rds
  deletion_protection = var.deletion_protection
}

module "elasticache" {
  source = "./modules/elasticache"

  project_name       = var.project_name
  private_subnet_ids = module.vpc.private_subnet_ids
  security_group_id  = module.vpc.redis_security_group_id
}

# RDS Secret Version (created after RDS to avoid circular dependency)
resource "aws_secretsmanager_secret_version" "rds" {
  secret_id = module.secrets_manager.rds_secret_id
  secret_string_wo = jsonencode({
    host     = module.rds.endpoint
    port     = tostring(module.rds.port)
    database = module.rds.database_name
    username = module.rds.username
    password = module.secrets_manager.rds_password
  })
  secret_string_wo_version = var.secret_versions.rds
}

# RDS Application User Secret Version (the migration container creates the user with this name and password)
resource "aws_secretsmanager_secret_version" "rds_app" {
  secret_id = module.secrets_manager.rds_app_secret_id
  secret_string_wo = jsonencode({
    host     = module.rds.endpoint
    port     = tostring(module.rds.port)
    database = module.rds.database_name
    username = "${var.project_name}_app"
    password = module.secrets_manager.rds_app_password
  })
  secret_string_wo_version = var.secret_versions.rds_app
}

module "acm" {
  source = "./modules/acm"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  domain_name     = var.domain_name
  app_domain_name = var.app_domain_name
  route53_zone_id = data.aws_route53_zone.main.zone_id
}

module "alb" {
  source = "./modules/alb"

  project_name               = var.project_name
  vpc_id                     = module.vpc.vpc_id
  subnet_ids                 = module.vpc.private_subnet_ids
  security_group_id          = module.vpc.alb_security_group_id
  certificate_arn            = module.acm.alb_certificate_arn
  api_certificate_arn        = module.acm.alb_api_certificate_arn
  alb_logs_bucket_name       = module.s3.alb_logs_bucket_name
  origin_verify_header_value = module.secrets_manager.alb_origin_verify_header_value
  deletion_protection        = var.deletion_protection
}

# CloudWatch Log Group (created before ECS to avoid circular dependency)
resource "aws_cloudwatch_log_group" "ecs" {
  name              = "/ecs/${var.project_name}-backend"
  retention_in_days = 14

  tags = {
    Name = "/ecs/${var.project_name}-backend"
  }
}

# ECR Repository (created before IAM to avoid circular dependency)
resource "aws_ecr_repository" "backend" {
  name                 = "${var.project_name}-backend"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = var.deletion_protection ? null : true

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = "${var.project_name}-backend"
  }
}

resource "aws_ecr_lifecycle_policy" "backend" {
  repository = aws_ecr_repository.backend.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "最新5世代のイメージを保持"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 5
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}

module "iam" {
  source = "./modules/iam"

  project_name           = var.project_name
  s3_storage_bucket_arn  = module.s3.storage_bucket_arn
  redis_cache_arn        = module.elasticache.cache_arn
  redis_user_arn         = module.elasticache.user_arn
  rds_secret_arn         = module.secrets_manager.rds_secret_arn
  ses_events_queue_arn   = module.ses.ses_events_queue_arn
  contact_mail_queue_arn = module.contact_mail.queue_arn
  app_secret_arns = [
    module.secrets_manager.rds_app_secret_arn,
    module.secrets_manager.jwt_secret_arn,
    module.secrets_manager.oidc_secret_arn
  ]
}

module "ecs" {
  source = "./modules/ecs"

  project_name            = var.project_name
  aws_region              = var.aws_region
  public_subnet_ids       = module.vpc.public_subnet_ids
  security_group_id       = module.vpc.ecs_security_group_id
  task_execution_role_arn = module.iam.ecs_task_execution_role_arn
  task_role_arn           = module.iam.ecs_task_role_arn
  target_group_arn        = module.alb.target_group_arn
  log_group_name          = aws_cloudwatch_log_group.ecs.name
  ecr_repository_url      = aws_ecr_repository.backend.repository_url
  redis_host              = module.elasticache.endpoint
  redis_port              = module.elasticache.port
  redis_username          = module.elasticache.username
  redis_cache_name        = module.elasticache.cluster_id
  rds_secret_arn          = module.secrets_manager.rds_secret_arn
  contact_mail_queue_name = module.contact_mail.queue_name
  contact_mail_forward_to = var.alert_email_address
}

module "cloudwatch" {
  source = "./modules/cloudwatch"

  project_name                 = var.project_name
  ecs_cluster_name             = module.ecs.cluster_name
  ecs_service_name             = module.ecs.service_name
  alb_arn_suffix               = module.alb.alb_arn_suffix
  target_group_arn_suffix      = module.alb.target_group_arn_suffix
  rds_instance_identifier      = module.rds.instance_identifier
  redis_cluster_id             = module.elasticache.cluster_id
  alert_email_address          = var.alert_email_address
  aws_account_id               = data.aws_caller_identity.current.account_id
  db_start_schedule_group_name = module.scheduler.db_start_schedule_group_name
}

# WAF Module (must be created before CloudFront)
module "waf" {
  source = "./modules/waf"

  providers = {
    aws = aws.us_east_1
  }

  project_name = var.project_name
}

module "cloudfront" {
  source = "./modules/cloudfront"

  project_name                         = var.project_name
  app_domain_name                      = var.app_domain_name
  certificate_arn                      = module.acm.cloudfront_certificate_arn
  frontend_bucket_regional_domain_name = module.s3.frontend_bucket_regional_domain_name
  api_domain_name                      = "api.${var.domain_name}"
  origin_verify_header_value           = module.secrets_manager.alb_origin_verify_header_value
  waf_web_acl_arn                      = module.waf.web_acl_arn
  alb_arn                              = module.alb.alb_arn
}

module "access_logs" {
  source = "./modules/access-logs"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  project_name                = var.project_name
  aws_region                  = var.aws_region
  aws_account_id              = data.aws_caller_identity.current.account_id
  waf_web_acl_arn             = module.waf.web_acl_arn
  cloudfront_distribution_arn = module.cloudfront.distribution_arn
  vpc_id                      = module.vpc.vpc_id
  watched_bucket_arns = [
    module.s3.storage_bucket_arn,
    "arn:aws:s3:::${var.project_name}-terraform-state" # backend.tf のバケット(手動で作る)
  ]
}

module "route53" {
  source = "./modules/route53"

  zone_id                             = data.aws_route53_zone.main.zone_id
  app_domain_name                     = var.app_domain_name
  api_domain_name                     = "api.${var.domain_name}"
  cloudfront_distribution_domain_name = module.cloudfront.distribution_domain_name
  cloudfront_hosted_zone_id           = "Z2FDTNDATAQYW2"
  alb_dns_name                        = module.alb.alb_dns_name
  alb_zone_id                         = module.alb.alb_zone_id
}

module "ses" {
  source = "./modules/ses"

  project_name        = var.project_name
  alert_sns_topic_arn = module.cloudwatch.sns_topic_arn
}

module "contact_mail" {
  source = "./modules/contact-mail"

  project_name    = var.project_name
  aws_region      = var.aws_region
  aws_account_id  = data.aws_caller_identity.current.account_id
  zone_id         = data.aws_route53_zone.main.zone_id
  domain_name     = var.domain_name
  contact_address = "info@${var.domain_name}"
  # SES は、受信ルールを作るときに、バケットに書けるかを確かめる。ポリシーから名前を取り、ポリシーを先に作らせる
  bucket_name           = aws_s3_bucket_policy.storage.bucket
  bucket_arn            = module.s3.storage_bucket_arn
  object_key_prefix     = local.contact_mail_prefix
  dead_letter_queue_arn = module.ses.dead_letter_queue_arn
}

# S3 Bucket Policies (applied after CloudFront creation to avoid circular dependency)
resource "aws_s3_bucket_policy" "frontend" {
  bucket = module.s3.frontend_bucket_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCloudFrontOAC"
        Effect = "Allow"
        Principal = {
          Service = "cloudfront.amazonaws.com"
        }
        Action   = "s3:GetObject"
        Resource = "${module.s3.frontend_bucket_arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = module.cloudfront.distribution_arn
          }
        }
      }
    ]
  })
}

resource "aws_s3_bucket_policy" "storage" {
  bucket = module.s3.storage_bucket_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowECSTaskAccess"
        Effect = "Allow"
        Principal = {
          AWS = module.iam.ecs_task_role_arn
        }
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = "${module.s3.storage_bucket_arn}/*"
      },
      {
        Sid    = "AllowSESContactMail"
        Effect = "Allow"
        Principal = {
          Service = "ses.amazonaws.com"
        }
        Action   = "s3:PutObject"
        Resource = "${module.s3.storage_bucket_arn}/${local.contact_mail_prefix}*"
        Condition = {
          StringEquals = {
            "AWS:SourceAccount" = data.aws_caller_identity.current.account_id
            "AWS:SourceArn"     = module.contact_mail.receipt_rule_arn
          }
        }
      }
    ]
  })
}

module "scheduler" {
  source = "./modules/scheduler"

  project_name            = var.project_name
  aws_region              = var.aws_region
  aws_account_id          = data.aws_caller_identity.current.account_id
  ecs_cluster_name        = module.ecs.cluster_name
  ecs_service_name        = module.ecs.service_name
  rds_instance_identifier = module.rds.instance_identifier
}
