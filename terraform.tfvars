name_prefix           = "dev"
cidr_block            = "10.0.0.0/16"
private_subnet_1_cidr = "10.0.1.0/24"
private_subnet_2_cidr = "10.0.2.0/24"
private_subnet_3_cidr = "10.0.3.0/24"
public_subnet_1_cidr  = "10.0.4.0/24"
public_subnet_2_cidr  = "10.0.5.0/24"
public_subnet_3_cidr  = "10.0.6.0/24"

# Your current public IP in /32 — update if your ISP IP changes
admin_cidr = "156.201.11.237/32"

# Optional: only if you want SSH lab access (SSM works without it)
# key_name = "devops-key"

# RDS (PostgreSQL)
db_engine              = "postgres"
db_name                = "appdb"
db_username            = "dbadmin"
db_engine_version      = "16"
db_instance_class      = "db.t4g.micro"
db_multi_az            = false
db_deletion_protection = true
db_skip_final_snapshot = false

# For lab teardown, temporarily set:
# db_deletion_protection = false
# db_skip_final_snapshot = true
