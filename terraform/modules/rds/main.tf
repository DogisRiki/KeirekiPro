# DB Subnet Group
resource "aws_db_subnet_group" "main" {
  name        = "${var.project_name}-db-subnet-group"
  description = "Subnet group for KeirekiPro RDS"
  subnet_ids  = var.private_subnet_ids

  tags = {
    Name = "${var.project_name}-db-subnet-group"
  }
}

# DB Parameter Group
resource "aws_db_parameter_group" "main" {
  name        = "${var.project_name}-db-params"
  family      = "postgres17"
  description = "Parameter group for KeirekiPro RDS"

  parameter {
    name  = "timezone"
    value = "Asia/Tokyo"
  }

  parameter {
    name  = "rds.force_ssl"
    value = "1"
    # Same as the value RDS returns: with the default "immediate", every plan shows this parameter as changed
    apply_method = "pending-reboot"
  }

  parameter {
    name  = "log_statement"
    value = "none"
  }

  parameter {
    name  = "log_min_duration_statement"
    value = "1000"
  }

  tags = {
    Name = "${var.project_name}-db-params"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# RDS Instance
resource "aws_db_instance" "main" {
  identifier = "${var.project_name}-db"

  # Engine
  # Major version only: auto_minor_version_upgrade moves the minor version, and a full version would make plan try to downgrade it
  engine         = "postgres"
  engine_version = "17"

  # Instance
  instance_class         = "db.t4g.micro"
  multi_az               = false
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [var.security_group_id]
  publicly_accessible    = false
  port                   = 5432

  # Storage
  storage_type          = "gp3"
  allocated_storage     = 20
  max_allocated_storage = 20
  storage_encrypted     = true

  # Database
  db_name             = "keireki_pro"
  username            = "keirekipro_master"
  password_wo         = var.db_password
  password_wo_version = var.db_password_version

  # Parameter group
  parameter_group_name = aws_db_parameter_group.main.name

  # Backup
  # Must fall while the scheduler keeps the instance running (the instance starts at 07:50 JST) and must not touch the maintenance window. 07:55-08:25 JST
  backup_retention_period   = 7
  backup_window             = "22:55-23:25"
  copy_tags_to_snapshot     = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "${var.project_name}-db-final-snapshot"

  # Maintenance
  # Must fall while the scheduler keeps the instance running (stopping it cancels pending maintenance). Wed 08:30-09:00 JST
  auto_minor_version_upgrade = true
  maintenance_window         = "Tue:23:30-Wed:00:00"

  # Monitoring
  enabled_cloudwatch_logs_exports = []
  performance_insights_enabled    = false

  # Protection
  deletion_protection = true

  tags = {
    Name = "${var.project_name}-db"
  }
}
