variable "db_engine" {
  type = string
}
variable "name_prefix" {
  type        = string
  description = "Prefix for RDS resource names and tags"
  default     = "dev"
}
variable "private_subnet_ids" {
  description = "Private subnet IDs (at least 2 AZs) for DB subnet Group"
  type        = list(string)
  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "RDS needs a DB subnet group spanning at least 2 private subnets"
  }
}
variable "vpc_security_group_ids" {
  description = "Security Group IDs attached to RDS"
  type        = list(string)
  validation {
    condition     = length(var.vpc_security_group_ids) > 0
    error_message = "At least one security group ID is required"
  }
}
variable "db_name" {
  description = "Initial database"
  type        = string
  default     = "appdb"
}
variable "db_username" {
  description = "Master username (password is generated and stored in Secrets Manager)"
  type        = string
  default     = "dbadmin"
}
variable "engine_version" {
  description = "PostgreSQL major version (AWS picks the latest minor)"
  type        = string
  default     = "16"
}
variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t4g.micro"
}
variable "allocated_storage" {
  description = "Initial Storage in GiB"
  type        = number
  default     = 10
}
variable "max_allocated_storage" {
  description = "Storage autoscaling ceiling in GiB (0 disable)"
  type        = number
  default     = 100
}
variable "backup_retention_period" {
  description = "Automated backup retention in day (0 disables)"
  type        = number
  default     = 7
}
variable "multi_az" {
  description = "Deploy a synchronous standby anther AZ (doubles instance cost)"
  type        = bool
  default     = false
}
variable "deletion_protection" {
  description = "Block deletion of the DB instance"
  type        = bool
  default     = true
}
variable "skip_final_snapshot" {
  description = "Skip the final snapshot on destroy (set true only for throwaway labs)"
  type        = bool
  default     = false
}
variable "kms_key_arn" {
  description = "Optional customer-managed KMS key ARN for storage encryption (null = aws/rds key)"
  type        = string
  default     = null
}
