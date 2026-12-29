output "vpc_id" {
  value = aws_vpc.main.id
}
output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = aws_vpc.main.cidr_block
}

output "private_subnet_ids" {
  description = "Private Subnet Ids in AZs in Order"
  value = [
    aws_subnet.private1.id,
    aws_subnet.private2.id,
    aws_subnet.private3.id
  ]
}
output "public_subnet_ids" {
  description = "Public Subnet IDs in AZs in Order"
  value = [
    aws_subnet.public1.id,
    aws_subnet.public2.id,
    aws_subnet.public3.id
  ]
}
