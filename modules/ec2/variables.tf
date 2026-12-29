variable "name_prefix" {
  description = "Prefix for instance names and IAM resources"
  type        = string
  default     = "dev"
}

variable "private_subnet_ids" {
  description = "Private subnet IDs (AZ order) for auth, ui, weather instances"
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) == 3
    error_message = "Need exactly 3 private subnet IDs."
  }
}

variable "public_subnet_ids" {
  description = "Public subnet IDs (AZ order)"
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) == 3
    error_message = "Need exactly 3 public subnet IDs."
  }
}

variable "security_group_ids" {
  description = "Map of role => security group ID (auth, ui, weather, bastion)"
  type        = map(string)

  validation {
    condition     = alltrue([for k in ["auth", "ui", "weather", "bastion"] : contains(keys(var.security_group_ids), k)])
    error_message = "security_group_ids must contain keys: auth, ui, weather, bastion."
  }
}

variable "key_name" {
  description = "Optional EC2 key pair for SSH (leave null to use SSM only)"
  type        = string
  default     = null
}
