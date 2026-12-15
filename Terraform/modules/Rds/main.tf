resource "aws_db_subnet_group" "default" {
  name       = "main"
  subnet_ids = [var.aws_subnet_1, var.aws_subnet_2]

  tags = {
    Name = "My DB subnet group"
  }
}

resource "aws_db_instance" "postgres" {
  identifier = "devops-postgres"

  engine         = "postgres"
  engine_version = "16"
  instance_class = "db.t3.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  manage_master_user_password = true
  apply_immediately           = true   # otherwise the change waits for the maintenance window
  port     = var.db_port

  db_subnet_group_name   = aws_db_subnet_group.default.name
  vpc_security_group_ids = [var.security_group_id]

  publicly_accessible = false
  multi_az            = false

  backup_retention_period = 1

  deletion_protection = false
  skip_final_snapshot = true
  final_snapshot_identifier = "devops-postgres-final"

  auto_minor_version_upgrade = true
}