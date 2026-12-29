# Considerations when provisioning RDS

RDS is a managed database service, so the decisions that matter are less about installing a database and more about **network isolation, credentials, backups, high availability, and lifecycle safety**. I'll go in the order I'd make the decisions — and how they fit this project.

### 1. Engine and version
- **Postgres or MySQL** are the usual picks; Aurora if you need higher performance/availability and accept the cost/complexity. MariaDB, SQL Server, and Oracle have their own quirks (option groups, licensing).
- **Pin the major version** explicitly (e.g. `engine_version = "16.4"`). Left loose, Terraform/AWS may pick a version that later isn't available for your instance class or triggers an unexpected upgrade.
- Decide on **minor version auto-upgrade** (`auto_minor_version_upgrade`). On for security patches in production; often off in labs for predictable restarts.

### 2. Network isolation — the most important part
- **Never set `publicly_accessible = true`**; keep the database in private subnets.
- Create a **DB subnet group** spanning at least 2 AZs — ideally all 3 private subnets from `module.vpc.private_subnet_ids`. RDS selects a primary and can fail over to another AZ.
- **Security group rule**: allow the database port (`5432` for Postgres, `3306` for MySQL) **only from application security group IDs** via `referenced_security_group_id` — never from `10.0.0.0/16`, never from `0.0.0.0/0`.
- The DB security group generally needs **no egress rules**: clients initiate the connections.
- This project's foundation fits: `module.security_groups.services_ids["auth"]` (and any other DB client) would be the sources.

### 3. Credentials and security
- **Never put the master password in `.tfvars`, source code, or Terraform state.** Use `manage_master_user_password = true` with Secrets Manager (AWS manages rotation), or reference an existing secret with `data.aws_secretsmanager_secret_version`.
- `storage_encrypted = true` with a **customer-managed KMS key** in production (not the default `aws/rds` key).
- Enforce **TLS in transit** through the parameter group (e.g. `rds.force_ssl = 1` for Postgres).
- Consider **IAM database authentication** for app-to-database access instead of long-lived passwords (supported on Postgres/MySQL; requires TLS).
- Enable **deletion protection** (`deletion_protection = true`) for anything real.
- Export **logs to CloudWatch** (`postgresql`, `upgrade`, `slowquery` etc.) and keep snapshots private — never publicly shared.

### 4. Sizing, storage, and performance
- Instance class: `db.t4g.micro`/`small` for labs, `db.m6g`/`r6g` for production workloads. **Graviton (`g` suffix) is usually cheaper** for comparable performance.
- Storage: **gp3** is the default recommendation; `io1`/`io2` only for sustained high IOPS. Enable **storage autoscaling** (`max_allocated_storage`) so you don't hit a full disk at 3 a.m., and provision `allocated_storage` with headroom.
- Always `storage_encrypted = true`.
- Don't size for peak forever — start small, monitor, then scale. RDS supports vertical scaling (instance class change) with a short downtime.
- Tuning belongs in a **custom parameter group** (`aws_db_parameter_group`); the default parameter group can't be modified. Be deliberate about `max_connections`, statement logging, timezone, etc.
- `apply_immediately = false` defers changes to the maintenance window; `true` gives faster feedback in dev.

### 5. High availability and uptime
- **Multi-AZ** (`multi_az = true`) creates a synchronous standby with automatic failover. It's for **availability**, not read scaling, and doubles instance cost.
- **Read replicas** (`aws_db_instance` with `replicate_source_db`, or Aurora replicas) are for read scaling and can be promoted — but replication is asynchronous (replica lag).
- Set **maintenance and backup windows** in low-traffic hours and keep them from overlapping.
- For planned engine upgrades, prefer **Blue/Green deployments** or replica promotion over in-place major upgrades.
- Know the failover behavior: the endpoint's DNS changes and connections drop briefly — applications must retry.

### 6. Backups and disaster recovery
- `backup_retention_period` (e.g. 7–35 days) enables **automated backups and point-in-time recovery**. `0` disables backups — never do that in production.
- **Final snapshot**: if `skip_final_snapshot = false`, you must provide `final_snapshot_identifier`. Otherwise destroying the DB loses the data. Pair with `deletion_protection = true`.
- Enable **copy tags to snapshots** and consider **cross-region snapshot copies** or a cross-region read replica depending on your RPO/RTO.
- Test restores regularly — an untested snapshot is not a backup.
- Take a manual snapshot (`aws_db_snapshot` or AWS Backup) before risky changes.

### 7. Monitoring and operations
- CloudWatch alarms for `CPUUtilization`, `FreeableMemory`, `FreeStorageSpace`, `DatabaseConnections`, `ReadIOPS`/`WriteIOPS`, `DiskQueueDepth`, and `ReplicaLag`.
- Enable **Performance Insights** and **Enhanced Monitoring** (needs an IAM role and `monitoring_interval`).
- Subscribe to **RDS events** (SNS) for failover, maintenance, and storage-full notifications.
- Watch for **storage full** and **connection exhaustion** — the two most common outages in small deployments.

### 8. Cost awareness
- Billed per instance-hour + provisioned storage + backup/snapshot storage beyond the free allowance + provisioned IOPS + data transfer.
- **Multi-AZ doubles** the instance cost; every read replica adds another instance.
- A **stopped** RDS instance still bills storage and **auto-restarts after 7 days**. Multi-AZ instances can't be stopped the same way.
- Aurora has different billing (ACU-hours and I/O); Serverless v2 scales down but has a minimum capacity.
- Clean up old manual snapshots and orphaned instances.

### 9. Terraform specifics
Key resources and gotchas:

```hcl
resource "aws_db_subnet_group" "main" {
  name       = "${var.name_prefix}-db"
  subnet_ids = module.vpc.private_subnet_ids
}

resource "aws_db_instance" "main" {
  identifier                   = "${var.name_prefix}-db"
  engine                       = "postgres"
  engine_version               = "16.4"
  instance_class               = "db.t4g.micro"
  allocated_storage            = 20
  max_allocated_storage        = 100
  storage_type                 = "gp3"
  storage_encrypted            = true
  db_subnet_group_name         = aws_db_subnet_group.main.name
  vpc_security_group_ids       = [aws_security_group.db.id]
  publicly_accessible          = false
  multi_az                     = false
  backup_retention_period      = 7
  deletion_protection          = true
  skip_final_snapshot          = false
  final_snapshot_identifier    = "${var.name_prefix}-db-final"
  manage_master_user_password  = true
  auto_minor_version_upgrade   = true
  apply_immediately            = false
  performance_insights_enabled = true

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [engine_version] # if upgrades are a deliberate process
  }
}
```

- The **DB security group** must allow the app SG(s) only, and those app modules must be wired to it (add a `db` role or a dedicated `database` module).
- Attributes that **force replacement** include `identifier` changes, `db_name` changes, some `engine` changes, and toggling `storage_encrypted`. Use `lifecycle { prevent_destroy = true }` on production databases and know which changes are in-place vs replacement.
- `availability_zone` is not needed for Multi-AZ (AWS picks the standby); setting it pins the primary.
- Never use the default VPC or default subnet group.
- Terraform-driven version upgrades can be disruptive — a common pattern is `ignore_changes` on `engine_version` plus a documented manual upgrade process.

### 10. How it fits this repo
The existing foundation is ready: private subnets across 3 AZs, a private route table to NAT, SG rules using `referenced_security_group_id`, and consistent tagging. Adding RDS later would mean:

1. A `db_subnet_group` over `module.vpc.private_subnet_ids`.
2. A DB security group accepting only from `auth` (and any other DB client) on the engine port.
3. A new `modules/rds` with the `aws_db_instance` — private, encrypted, credentials in Secrets Manager.
4. Root outputs for the endpoint (and secret ARN).

### Quick pre-provision checklist
- [ ] Private subnets + DB subnet group across ≥2 AZs
- [ ] `publicly_accessible = false`
- [ ] SG ingress only from app SG IDs on the DB port
- [ ] `storage_encrypted = true` (customer-managed KMS key for production)
- [ ] Master password in Secrets Manager, not in code or state
- [ ] `backup_retention_period > 0` + tested restore
- [ ] `deletion_protection = true` + `skip_final_snapshot = false` + `final_snapshot_identifier`
- [ ] Monitoring/alarms + log exports enabled
- [ ] Maintenance/backup windows set
- [ ] Multi-AZ decision documented (cost vs availability)
- [ ] `prevent_destroy` in Terraform for real data
