terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "s3" {
    # bucket = "tf-state-<your-account-id>-us-east-1"
    // getting after running bootstrap files
    /// terraform init -backend-config="bucket=tf-state-<account-id>-us-east-1"
    key          = "dev/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
  required_version = ">= 1.11.0"
}
provider "aws" {
  region = "us-east-1"
}
