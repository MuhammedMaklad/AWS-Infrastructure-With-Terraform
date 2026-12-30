locals {
  db_ssm_prefix = "/${var.name_prefix}/db"
}

resource "aws_ssm_parameter" "db_name" {
  name  = "${local.db_ssm_prefix}/name"
  type  = "String"
  value = module.rds.db_name       # add output to modules/rds/outputs.tf
  tags  = { Name = "${var.name_prefix}-db-name" }
}

resource "aws_ssm_parameter" "db_username" {
  name  = "${local.db_ssm_prefix}/username"
  type  = "String"
  value = module.rds.db_username   # add output to modules/rds/outputs.tf
  tags  = { Name = "${var.name_prefix}-db-username" }
}

resource "aws_ssm_parameter" "db_endpoint" {
  name  = "${local.db_ssm_prefix}/endpoint"
  type  = "String"
  value = module.rds.db_endpoint
  tags  = { Name = "${var.name_prefix}-db-endpoint" }
}

resource "aws_ssm_parameter" "db_secret_arn" {
  name  = "${local.db_ssm_prefix}/secret_arn"
  type  = "String"
  value = module.rds.master_user_secret_arn
  tags  = { Name = "${var.name_prefix}-db-secret-arn" }
}

/*
[[Note]]
manage_master_user_password = true
That makes RDS create and own the secret in Secrets Manager
-----------------------

resource "aws_secretsmanager_secret" "db_password" {
  name = "moderndevops.db.password"
}
resource "aws_secretsmanager_secret_version" "db_password" {
  secret_id = aws_secretsmanager_secret.db_password.id
  secret_string = module.rds.db_instance_password
}

*/
