module "vpc" {
  source = "./modules/vpc"

  cidr_block            = var.cidr_block
  private_subnet_1_cidr = var.private_subnet_1_cidr
  private_subnet_2_cidr = var.private_subnet_2_cidr
  private_subnet_3_cidr = var.private_subnet_3_cidr
  public_subnet_1_cidr  = var.public_subnet_1_cidr
  public_subnet_2_cidr  = var.public_subnet_2_cidr
  public_subnet_3_cidr  = var.public_subnet_3_cidr
}

module "security_groups" {
  source = "./modules/security_groups"

  vpc_id      = module.vpc.vpc_id
  vpc_cidr    = module.vpc.vpc_cidr
  name_prefix = var.name_prefix
  admin_cidr  = var.admin_cidr
}

module "ec2" {
  source = "./modules/ec2"

  name_prefix        = var.name_prefix
  private_subnet_ids = module.vpc.private_subnet_ids
  public_subnet_ids  = module.vpc.public_subnet_ids
  key_name           = var.key_name

  security_group_ids = {
    auth    = module.security_groups.services_ids["auth"]
    ui      = module.security_groups.services_ids["ui"]
    weather = module.security_groups.services_ids["weather"]
    bastion = module.security_groups.bastion_id
  }
}
