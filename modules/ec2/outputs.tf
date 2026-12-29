output "instance_ids" {
  description = "Map of role => instance ID"
  value       = { for k, i in aws_instance.this : k => i.id }
}

output "private_ips" {
  description = "Map of role => private IP"
  value       = { for k, i in aws_instance.this : k => i.private_ip }
}

output "bastion_public_ip" {
  description = "Public IP of the bastion"
  value       = aws_instance.this["bastion"].public_ip
}

output "ssm_role_name" {
  description = "IAM role attached to the instances"
  value       = aws_iam_role.ssm.name
}
