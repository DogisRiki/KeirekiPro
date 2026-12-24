resource "aws_ecs_cluster" "main" {
  name = "${var.project_name}-cluster"

  setting {
    name  = "containerInsights"
    value = "disabled"
  }

  tags = {
    Name = "${var.project_name}-cluster"
  }
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name = aws_ecs_cluster.main.name

  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    base              = 0
    weight            = 1
    capacity_provider = "FARGATE"
  }
}

resource "aws_ecs_task_definition" "backend" {
  family                   = "${var.project_name}-backend-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "1024"
  execution_role_arn       = var.task_execution_role_arn
  task_role_arn            = var.task_role_arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([
    # Applies the migrations as the RDS master user, grants the application user, and exits before the application starts
    {
      name      = "${var.project_name}-backend-migrate"
      image     = "${var.ecr_repository_url}:placeholder"
      essential = false
      command   = ["migrate"]

      environment = [
        {
          name  = "TZ"
          value = "Asia/Tokyo"
        },
        {
          name  = "KEIREKIPRO_ENV"
          value = "prod"
        }
      ]

      secrets = [
        {
          name      = "KEIREKIPRO_DB_ADMIN_USERNAME"
          valueFrom = "${var.rds_secret_arn}:username::"
        },
        {
          name      = "KEIREKIPRO_DB_ADMIN_PASSWORD"
          valueFrom = "${var.rds_secret_arn}:password::"
        }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = var.log_group_name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "ecs"
        }
      }

      memoryReservation = 64
    },
    {
      name      = "${var.project_name}-backend"
      image     = "${var.ecr_repository_url}:placeholder"
      essential = true

      dependsOn = [
        {
          containerName = "${var.project_name}-backend-migrate"
          condition     = "SUCCESS"
        }
      ]

      portMappings = [
        {
          containerPort = 8080
          hostPort      = 8080
          protocol      = "tcp"
        }
      ]

      environment = [
        {
          name  = "TZ"
          value = "Asia/Tokyo"
        },
        {
          name  = "KEIREKIPRO_ENV"
          value = "prod"
        },
        {
          name  = "KEIREKIPRO_REDIS_HOST"
          value = var.redis_host
        },
        {
          name  = "KEIREKIPRO_REDIS_PORT"
          value = tostring(var.redis_port)
        },
        {
          name  = "KEIREKIPRO_REDIS_USERNAME"
          value = var.redis_username
        },
        {
          name  = "KEIREKIPRO_REDIS_CACHE_NAME"
          value = var.redis_cache_name
        },
        {
          name  = "KEIREKIPRO_CONTACT_QUEUE_NAME"
          value = var.contact_mail_queue_name
        },
        {
          name  = "KEIREKIPRO_CONTACT_FORWARD_TO"
          value = var.contact_mail_forward_to
        }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = var.log_group_name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "ecs"
        }
      }

      healthCheck = {
        command     = ["CMD-SHELL", "curl -f http://localhost:8080/healthz || exit 1"]
        interval    = 30
        timeout     = 5
        startPeriod = 180
        retries     = 3
      }

      memoryReservation = 896
      stopTimeout       = 120
    }
  ])

  tags = {
    Name = "${var.project_name}-backend-task"
  }
}

resource "aws_ecs_service" "backend" {
  name             = "${var.project_name}-backend-service"
  cluster          = aws_ecs_cluster.main.id
  task_definition  = aws_ecs_task_definition.backend.arn
  desired_count    = 0
  launch_type      = "FARGATE"
  platform_version = "LATEST"

  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 180

  network_configuration {
    subnets          = var.public_subnet_ids
    security_groups  = [var.security_group_id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = "${var.project_name}-backend"
    container_port   = 8080
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  lifecycle {
    ignore_changes = [desired_count, task_definition]
  }

  tags = {
    Name = "${var.project_name}-backend-service"
  }
}

resource "aws_appautoscaling_target" "ecs" {
  max_capacity       = 2
  min_capacity       = 1
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.backend.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "ecs_cpu" {
  name               = "${var.project_name}-ecs-cpu-scaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.ecs.resource_id
  scalable_dimension = aws_appautoscaling_target.ecs.scalable_dimension
  service_namespace  = aws_appautoscaling_target.ecs.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = 60.0
    scale_in_cooldown  = 300
    scale_out_cooldown = 300
  }
}
