variable "name_prefix" {
  description = "Prefix for resource names and tags"
  type        = string
  default     = "dev"
}

variable "admin_cidr" {
  description = "Your public IP in /32 for SSH to the bastion — never 0.0.0.0/0"
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && endswith(var.admin_cidr, "/32") && var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must be a valid /32 CIDR such as 203.0.113.10/32."
  }
}

variable "key_name" {
  description = "Optional existing EC2 key pair name for SSH lab access (SSM works without it)"
  type        = string
  default     = null
}

variable "cidr_block" {
  description = "VPC CIDR block"
  type        = string
}

variable "private_subnet_1_cidr" {
  description = "Private subnet 1 CIDR (AZ 1)"
  type        = string
}

variable "private_subnet_2_cidr" {
  description = "Private subnet 2 CIDR (AZ 2)"
  type        = string
}

variable "private_subnet_3_cidr" {
  description = "Private subnet 3 CIDR (AZ 3)"
  type        = string
}

variable "public_subnet_1_cidr" {
  description = "Public subnet 1 CIDR (AZ 1)"
  type        = string
}

variable "public_subnet_2_cidr" {
  description = "Public subnet 2 CIDR (AZ 2)"
  type        = string
}

variable "public_subnet_3_cidr" {
  description = "Public subnet 3 CIDR (AZ 3)"
  type        = string
}
variable "db_engine" {
  description = "RDS engine (module currently targets PostgreSQL)"
  type        = string
  default     = "postgres"
}

variable "db_name" {
  description = "Initial PostgreSQL database name"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "PostgreSQL master username (password lives in Secrets Manager)"
  type        = string
  default     = "dbadmin"
}

variable "db_engine_version" {
  description = "PostgreSQL major version"
  type        = string
  default     = "16"
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t4g.micro"
}

variable "db_multi_az" {
  description = "Enable Multi-AZ standby (costs ~2x instance)"
  type        = bool
  default     = false
}

variable "db_deletion_protection" {
  description = "Block deletion of RDS instance"
  type        = bool
  default     = true
}

variable "db_skip_final_snapshot" {
  description = "Skip final snapshot on destroy (lab teardown only)"
  type        = bool
  default     = false
}

variable "db_kms_key_arn" {
  description = "Optional customer-managed KMS key for RDS storage encryption"
  type        = string
  default     = null
}
