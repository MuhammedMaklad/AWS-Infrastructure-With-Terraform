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
