variable "vpc_id" {
  description = "VPC ID where the security groups are created"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR block — used for DNS egress to the VPC resolver"
  type        = string
}

variable "name_prefix" {
  description = "Name prefix for security groups"
  type        = string
  default     = "dev"
}

variable "admin_cidr" {
  description = "Admin public IP in /32 — never 0.0.0.0/0"
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && endswith(var.admin_cidr, "/32") && var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must be a valid /32 CIDR such as 203.0.113.10/32."
  }
}
