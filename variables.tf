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
