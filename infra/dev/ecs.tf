variable "way_image_tag" {
  description = "Tag of the Linux ARM64 WAY server image in the dev ECR repository."
  type        = string
  nullable    = false
}

variable "expose_api_docs" {
  description = "Serve the OpenAPI document and Swagger UI, behind the password in api-docs.tf."
  type        = bool
  default     = true
  nullable    = false
}

# No passenger web is deployed yet. `.invalid` is reserved and never resolves, so
# nobody else can receive the participation code carried by an invitation link.
variable "invitation_web_base_url" {
  description = "Base URL of the passenger web used in invitation links. Only use a host you control."
  type        = string
  default     = "https://passenger-web.invalid"
  nullable    = false
}

data "aws_region" "current" {}

locals {
  way_db_master_secret_arn = aws_db_instance.way.master_user_secret[0].secret_arn

  # Signing keys live in SSM Parameter Store as SecureString, outside Terraform state.
  # Create or rotate them with `aws ssm put-parameter --overwrite`; each value is a
  # base64 string of at least 32 decoded bytes with no trailing newline.
  signing_key_parameter_prefix = "/way/dev"
  signing_key_parameter_arns = {
    WAY_PASSENGER_ACCESS_TOKEN_SECRET = "arn:aws:ssm:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:parameter${local.signing_key_parameter_prefix}/passenger-access-token-secret"
    WAY_DRIVER_ACCESS_TOKEN_SECRET    = "arn:aws:ssm:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:parameter${local.signing_key_parameter_prefix}/driver-access-token-secret"
  }
}

resource "aws_ecs_cluster" "way" {
  name = "way-dev"
}

resource "aws_cloudwatch_log_group" "way" {
  name              = "/ecs/way-dev/way-server"
  retention_in_days = 14
}

resource "aws_iam_role" "ecs_execution" {
  name = "way-dev-ecs-execution"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.expected_account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "ecs_execution" {
  name = "way-dev-ecs-execution"
  role = aws_iam_role.ecs_execution.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
        ]
        Resource = aws_ecr_repository.way.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.way.arn}:log-stream:*"
      },
      {
        Effect   = "Allow"
        Action   = "ssm:GetParameters"
        Resource = values(local.signing_key_parameter_arns)
      },
    ]
  })
}

# The task role is used by processes inside the running task, unlike the execution
# role above. It grants two things:
# - The app reads the database secret itself. RDS rotates the master password, and
#   a value injected at container start would go stale.
# - The agent added by ECS Exec opens an outbound Session Manager channel, used to
#   port forward to the private database (see db-tunnel.sh). No inbound port is opened.
resource "aws_iam_role" "ecs_task" {
  name = "way-dev-ecs-task"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.expected_account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "ecs_task" {
  name = "way-dev-ecs-task"
  role = aws_iam_role.ecs_task.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:DescribeSecret",
          "secretsmanager:GetSecretValue",
        ]
        Resource = [local.way_db_master_secret_arn]
      },
      {
        Effect = "Allow"
        Action = [
          "ssmmessages:CreateControlChannel",
          "ssmmessages:CreateDataChannel",
          "ssmmessages:OpenControlChannel",
          "ssmmessages:OpenDataChannel",
        ]
        Resource = "*"
      },
    ]
  })
}

resource "aws_ecs_task_definition" "way" {
  family                   = "way-server"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "512"
  memory                   = "1024"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([{
    name      = "way-server"
    image     = "${aws_ecr_repository.way.repository_url}:${var.way_image_tag}"
    essential = true

    portMappings = [{
      containerPort = 8080
      protocol      = "tcp"
    }]

    environment = concat(
      # The wrapper driver treats the username as a secret ID. It reads the current
      # password from Secrets Manager and reads it again when MySQL rejects it.
      [
        {
          name  = "SPRING_DATASOURCE_URL"
          value = "jdbc-secretsmanager:mysql://${aws_db_instance.way.endpoint}/${aws_db_instance.way.db_name}?sslMode=REQUIRED"
        },
        {
          name  = "SPRING_DATASOURCE_DRIVER_CLASS_NAME"
          value = "com.amazonaws.secretsmanager.sql.AWSSecretsManagerMySQLDriver"
        },
        {
          name  = "SPRING_DATASOURCE_USERNAME"
          value = local.way_db_master_secret_arn
        },
        {
          name  = "AWS_SECRET_JDBC_REGION"
          value = data.aws_region.current.region
        },
        {
          name  = "WAY_PICKUP_INVITATION_WEB_BASE_URL"
          value = var.invitation_web_base_url
        },
      ],
      # A relative server URL keeps "Try it out" on the HTTPS address in the browser.
      # The app only sees HTTP from the load balancer and would advertise http://.
      var.expose_api_docs ? [
        { name = "SPRINGDOC_OPEN_API_SERVERS_0_URL", value = "/" },
        ] : [
        { name = "SPRINGDOC_API_DOCS_ENABLED", value = "false" },
        { name = "SPRINGDOC_SWAGGER_UI_ENABLED", value = "false" },
      ],
    )

    secrets = [for env_name, arn in local.signing_key_parameter_arns : { name = env_name, valueFrom = arn }]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.way.name
        awslogs-region        = aws_cloudwatch_log_group.way.region
        awslogs-stream-prefix = "ecs"
      }
    }
  }])

  # Turn the docs on only after CloudFront asks for the password. If that update
  # fails, the running task keeps them off.
  depends_on = [aws_cloudfront_distribution.way]
}

resource "aws_ecs_service" "way" {
  name                  = "way-server"
  cluster               = aws_ecs_cluster.way.arn
  task_definition       = aws_ecs_task_definition.way.arn
  launch_type           = "FARGATE"
  platform_version      = "1.4.0"
  desired_count         = 1
  wait_for_steady_state = true

  # Applies to tasks started after this is turned on.
  enable_execute_command = true

  # The app needs about 40 seconds to start; do not let health checks kill it first.
  health_check_grace_period_seconds = 120

  load_balancer {
    target_group_arn = aws_lb_target_group.way.arn
    container_name   = "way-server"
    container_port   = 8080
  }

  network_configuration {
    subnets          = [aws_subnet.ecs.id]
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = true
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  depends_on = [
    aws_lb_listener_rule.forward_from_cloudfront,
    aws_vpc_security_group_ingress_rule.ecs_from_alb,
    aws_iam_role_policy.ecs_execution,
    aws_iam_role_policy.ecs_task,
    aws_route_table_association.ecs,
    aws_vpc_security_group_egress_rule.ecs_https,
    aws_vpc_security_group_egress_rule.ecs_to_db,
    aws_vpc_security_group_ingress_rule.db_from_ecs,
  ]
}
