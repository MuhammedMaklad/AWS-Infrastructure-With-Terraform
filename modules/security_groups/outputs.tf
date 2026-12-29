output "bastion_id" {
  description = "Security group ID for the bastion"
  value       = aws_security_group.bastion.id
}

output "services_ids" {
  description = "Map of service name => security group ID"
  value = {
    for k, sg in aws_security_group.service : k => sg.id
  }
}

output "db_id" {
  description = "Security Group ID for RDS"
  value       = aws_security_group.db.id
}
