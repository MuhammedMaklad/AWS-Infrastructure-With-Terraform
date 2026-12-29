output "vpc_id" {
  value = module.vpc.vpc_id
}
output "instance_ids" {
  value = module.ec2.instance_ids
}
output "private_ips" {
  value = module.ec2.private_ips
}
output "bastion_public_ip" {
  value = module.ec2.bastion_public_ip
}
output "service_sg_ids" {
  value = module.security_groups.services_ids
}

output "db_endpoint" {
  value = module.rds.db_endpoint
}

output "db_address" {
  value = module.rds.db_address
}

output "db_port" {
  value = module.rds.db_port
}

output "db_secret_arn" {
  value = module.rds.master_user_secret_arn
}
