# Considerations when provisioning EC2

EC2 is where most people start and where most production incidents start. The instance itself is the easy part — `ami` + `instance_type` + `subnet_id`. The considerations that matter are about **network placement, access, identity, storage, and lifecycle**. I'll go in the order I'd make the decisions.

### 1. Where does it live? (Subnet & addressing)
- **Default to private subnets.** Your VPC has 3 private subnets across 3 AZs — that's where app workloads belong. Public subnets are only for load balancers, NAT gateways, and (rarely) a hardened jump host.
- **No public IP on private instances.** Outbound access goes through the NAT (or endpoints). Inbound admin access goes through **SSM Session Manager**, not SSH.
- **Match subnet → AZ:** an instance in `private1` runs in `data.aws_availability_zones...names[0]`. Pick the subnet per AZ deliberately — don't just drop everything in one subnet.
- If an instance really needs a public IP: `associate_public_ip_address = true` gives a dynamic one (changes on stop/start unless Elastic IP). Public IPv4 addresses are billed hourly now — another reason to avoid them.
- In Terraform, for a non-default VPC use **`vpc_security_group_ids`** (not `security_groups`, which is for default-VPC/EC2-Classic use and expects names).

### 2. AMI — don't hardcode, don't auto-drift
- **Don't hardcode AMI IDs** (they're region-specific and go stale). Use a `data "aws_ami"` with `owners = ["amazon"]` (or your own account for golden AMIs), `most_recent = true`, and filters on name/architecture — or the public SSM parameter `/aws/service/ami-amazon-linux-latest/...`.
- **Architecture must match instance type:** `x86_64` for `t3`/`m7i`, `arm64` for Graviton `t4g`/`m8g`.
- **Be careful with `most_recent = true`:** when a new AMI publishes, your next `plan` shows the instance **must be replaced**. Either pin the resolved ID (e.g. via a variable / SSM parameter) or set `lifecycle { ignore_changes = [ami] }` so AMI updates are a deliberate rollout, not a surprise replacement.
- Prefer a minimal base OS: Amazon Linux 2023 or Ubuntu LTS. Consider a **golden AMI / launch template** later instead of long `user_data`.

### 3. Instance type, sizing & cost
- Start small (`t3.micro`/`t4g.micro` fits free tier for t2/t3.micro depending on account). Burstable (T) is fine for low load; memory-bound apps need R-series; steady CPU needs M/C.
- **Graviton (`t4g`, `m7g`)** is usually cheaper and faster for the same class — worth defaulting to for Linux workloads, just pair with `arm64` AMI.
- Costs beyond the instance: **EBS GB-month**, public IPv4 hourly, data transfer out, snapshots, and **stopped-instance storage** (EBS keeps billing, compute doesn't). Spot for interruptible/non-prod; savings plans later.
- **Stop vs terminate:** `instance_initiated_shutdown_behavior = "stop"` protects a standalone instance from an OS shutdown terminating it; `disable_api_termination = true` adds termination protection. For cattle workloads, ASG is the better answer than these flags.

### 4. Security groups & network security
- **Never use the default security group** — create a dedicated SG per tier/role.
- **Ingress: no `0.0.0.0/0` on 22/3389 — ever.** Ideally no SSH/RDP rules at all. Reference SG IDs (not CIDRs) for app → DB, ALB → app.
- Egress: restrict to what's needed (443 to endpoints/internet); don't leave all-open if the workload doesn't need it.
- Private subnet egress depends on your route table + NAT (or **VPC endpoints**). For SSM to work from private subnets, the instance needs outbound 443 to `ssm`, `ssmmessages`, `ec2messages` — via NAT or those three interface endpoints.
- Public-facing apps sit behind an ALB, not directly on the instance.

### 5. Access — kill SSH, use Session Manager
- **Use SSM Session Manager** instead of key pairs: attach an IAM instance profile with `AmazonSSMManagedInstanceCore` (plus billing for shell logging if desired), and connect with `aws ssm start-session --target i-...`. No open ports, no key to lose, auditable sessions.
- If you must use SSH: `key_name` references an EC2 key pair; the private key never touches the repo or Terraform; restrict to a bastion/VPN CIDR. Still second choice.
- **Never put secrets in `user_data`** — it's readable from inside the instance by anyone with metadata access and is stored in Terraform state. Use **Secrets Manager / SSM Parameter Store** with the instance role reading them at boot.

### 6. IAM — least privilege only
- **Never put access keys on an instance.** Attach an **instance profile** whose role has the minimum permissions the workload needs.
- `AmazonSSMManagedInstanceCore` only if using Session Manager; add CloudWatch agent policy if shipping logs/metrics; scope S3 bucket access to specific buckets.
- The instance role is the instance's identity — review it like a user.

### 7. Metadata hardening (IMDSv2)
Set:
```hcl
metadata_options {
  http_tokens                 = "required"   # enforce IMDSv2, blocks SSRF credential theft via IMDSv1
  http_endpoint               = "enabled"
  http_put_response_hop_limit = 1
}
```
IMDSv1 is still allowed unless you set this. Containers need hop limit >1 only if they use the metadata service — don't raise it casually.

### 8. Storage (EBS) & encryption
- Root volume: **`gp3`** (cheaper/better baseline than gp2), sized deliberately, **`encrypted = true`**, `delete_on_termination = true` (or false if you need to preserve data).
- Account-level EBS default encryption may already be on, but **declare it in code** — don't rely on account settings you didn't codify.
- Decide on backups: EBS snapshots / AWS Backup / AMI pipeline. Snapshots cost storage — lifecycle them.
- Never store durable data only on the root volume; use RDS/S3/EFS for that.

### 9. Bootstrapping & operations
- **`user_data`** runs once at first boot (cloud-init semantics) — changing it later does not re-run on the existing instance. Keep it small (16 KB limit), idempotent, and secret-free. `templatefile()` is handy for injecting non-secret values.
- Install/configure CloudWatch agent for logs + memory/disk metrics; default EC2 metrics are CPU/network only.
- Patching: use **SSM Patch Manager**; don't hand-patch over SSH.
- Monitoring: CloudWatch alarms on StatusCheckFailed / CPU / disk; enable `monitoring = true` only if you need detailed (1-min) metrics — it's extra cost.

### 10. Terraform lifecycle & state
- Changing `ami`, `instance_type` sometimes requires stop/start; many attributes **force replacement** — read the `plan` every time. An unexpected `-/+` on an instance is an outage.
- `user_data` changes: know whether your provider version replaces, stops/starts, or ignores — verify in `plan`.
- Standalone instances are **stateful pets**; state is your inventory. Output `instance_id`, `private_ip`, `arn`, and tag everything (`Name`, `Environment`, `Owner`, `ManagedBy`). Protect production stateful instances with `prevent_destroy` and termination protection.
- For anything stateless and replicated: **Auto Scaling Group + launch template**, not a pile of `aws_instance` resources.

### 11. Prerequisite check against your repo right now
Your `modules/vpc` exports only `vpc_id` (and `outputs.tf` has that one output). To place EC2 correctly you still need module outputs for **`private_subnet_ids` / `public_subnet_ids`** and a security-group module/resource — plan those before writing an EC2 module. Also: the three public route-table associations in `modules/vpc/main.tf` still pass `aws_subnet.publicX` without `.id` (needs fixing before any plan succeeds), and the VPC stack itself hasn't been applied yet.

**Mentor's bottom line:** the instance definition is 10 lines; the other 90% is *which subnet, which role, which SG, which AMI, is it encrypted, can anyone reach it, and what happens when the AMI or Terraform decides to replace it*. Write the private-subnet + SSM + no-SSH + IMDSv2 + encrypted gp3 pattern from day one and you'll never have to retrofit it.
