output "db_identifier" {
  description = "RDS instance identifier"
  value       = aws_db_instance.db.identifier
}
output "db_name" {
  description = "Initial database name"
  value       = aws_db_instance.db.db_name
}
output "db_address" {
  description = "DNS hostname of the RDS instance (no port)"
  value       = aws_db_instance.db.address
}

output "db_username" {
  description = "Master username"
  value       = aws_db_instance.db.username
}

output "db_endpoint" {
  description = "host:port endpoint of RDS instance"
  value       = aws_db_instance.db.endpoint
}

output "db_port" {
  description = "Port the RDS instance listens on"
  value       = aws_db_instance.db.port
}

output "master_user_secret_arn" {
  description = "ARN of the Secrets Manager secret holding the master password"
  value       = try(aws_db_instance.db.master_user_secret[0].secret_arn, null)
}
