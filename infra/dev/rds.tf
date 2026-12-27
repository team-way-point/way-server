resource "aws_db_subnet_group" "way" {
  name       = "way-dev-mysql"
  subnet_ids = [for subnet in aws_subnet.db : subnet.id]
}

resource "aws_db_parameter_group" "way" {
  name_prefix = "way-dev-mysql-"
  family      = "mysql8.4"

  parameter {
    name  = "require_secure_transport"
    value = "1"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_db_instance" "way" {
  identifier     = "way-dev-mysql"
  engine         = "mysql"
  engine_version = "8.4"
  instance_class = "db.t4g.micro"
  db_name        = "way"
  port           = 3306

  username                    = "way_admin"
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.way.name
  vpc_security_group_ids = [aws_security_group.db.id]
  parameter_group_name   = aws_db_parameter_group.way.name
  publicly_accessible    = false
  multi_az               = false

  allocated_storage         = 20
  storage_type              = "gp3"
  storage_encrypted         = true
  backup_retention_period   = 7
  final_snapshot_identifier = "way-dev-mysql-final"
}

output "rds_endpoint" {
  value = aws_db_instance.way.endpoint
}

output "rds_master_secret_arn" {
  value = aws_db_instance.way.master_user_secret[0].secret_arn
}
