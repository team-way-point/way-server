terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
}

locals {
  expected_account_id = "627807502782"
}

provider "aws" {
  profile             = "way-tf"
  region              = "ap-northeast-2"
  allowed_account_ids = [local.expected_account_id]

  default_tags {
    tags = {
      Project     = "way"
      Environment = "dev"
    }
  }
}

data "aws_caller_identity" "current" {}

resource "aws_vpc" "way" {
  cidr_block           = "10.40.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "way-dev" }
}

resource "aws_internet_gateway" "way" {
  vpc_id = aws_vpc.way.id
  tags   = { Name = "way-dev" }
}

resource "aws_subnet" "ecs" {
  vpc_id               = aws_vpc.way.id
  cidr_block           = "10.40.1.0/24"
  availability_zone_id = "apne2-az1"
  tags                 = { Name = "way-dev-ecs-public" }
}

resource "aws_subnet" "db" {
  for_each = {
    apne2-az1 = "10.40.10.0/24"
    apne2-az3 = "10.40.20.0/24"
  }

  vpc_id               = aws_vpc.way.id
  cidr_block           = each.value
  availability_zone_id = each.key
  tags                 = { Name = "way-dev-db-${each.key}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.way.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.way.id
  }

  tags = { Name = "way-dev-public" }
}

resource "aws_route_table_association" "ecs" {
  subnet_id      = aws_subnet.ecs.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "ecs" {
  name        = "way-dev-ecs"
  description = "WAY ECS tasks"
  vpc_id      = aws_vpc.way.id
}

resource "aws_security_group" "db" {
  name        = "way-dev-rds"
  description = "WAY RDS MySQL"
  vpc_id      = aws_vpc.way.id
}

resource "aws_vpc_security_group_egress_rule" "ecs_https" {
  security_group_id = aws_security_group.ecs.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "ecs_to_db" {
  security_group_id            = aws_security_group.ecs.id
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_vpc_security_group_ingress_rule" "db_from_ecs" {
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.ecs.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_ecr_repository" "way" {
  name                 = "way"
  image_tag_mutability = "IMMUTABLE"
}

output "ecr_repository_url" {
  value = aws_ecr_repository.way.repository_url
}

output "execution_arn" {
  value = data.aws_caller_identity.current.arn

  precondition {
    condition = startswith(
      data.aws_caller_identity.current.arn,
      "arn:aws:sts::${local.expected_account_id}:assumed-role/WayTerraform/"
    )
    error_message = "Use the WayTerraform role in the expected AWS account with the way-tf profile."
  }
}
