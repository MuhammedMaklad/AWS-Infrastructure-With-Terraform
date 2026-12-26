# What to consider when provisioning a VPC in AWS

Good question — and the right time to ask it is *before* the VPC accumulates subnets and workloads. A VPC is the foundation of everything else in an account: a mistake here is expensive to undo. I'll walk you through it in the order I'd actually decide things, then map it back to your code.

### 1. CIDR planning — decide this first, it's the hardest to change
- **Pick the address space around everything it must talk to**, not in isolation: on-prem (VPN / Direct Connect), other VPCs you'll peer, partner/acquired networks, Transit Gateway. Overlapping CIDRs cannot be peered or routed — that's the classic painful mistake.
- **Size for growth.** `/16` (`10.0.0.0/16` — what you have) is the common default: 65,536 addresses. Shrinking later is a rebuild; enlarging is possible only by adding secondary CIDR blocks.
- **Remember AWS reserves 5 IPs per subnet** (network, router, DNS, future use, broadcast) — so a `/28` gives you 11 usable, not 16.
- **Subnet size by role:** typical pattern is `/24` for public and `/20`–`/22` for private app subnets when you expect EKS/ECS scale.
- Plan **IPv6** now if there's any chance you'll need it — dual-stack VPCs are easy to enable up front, awkward to retrofit.

### 2. Region and Availability Zones
- Decide the **region** for latency, data-residency, and service availability — and make it a variable, not a hardcoded literal.
- Design for **multi-AZ from day one**: at least 2 AZs (3 for serious production). One subnet per AZ per tier.
- Be aware that **AZ *names* differ per account** (your `us-east-1a` isn't the same physical zone as another account's). If you build multi-account/multi-region, map by **AZ ID** (`use1-az1`) for consistency.

### 3. Subnet tiers and routing — "public" is defined by its route table, not its name
- **Public subnets:** route `0.0.0.0/0` to an **Internet Gateway**, and instances get public IPs/ELB. Only load balancers/bastions should really live here.
- **Private subnets:** route `0.0.0.0/0` to a **NAT Gateway** (for outbound). App servers, containers, EKS nodes go here.
- **Isolated subnets:** no internet route at all — RDS, ElastiCache, internal-only services.
- **NAT Gateway:** costs per hour + per GB processed. Single NAT saves money in dev but breaks HA if its AZ fails; production should have **one NAT per AZ**. Ask yourself whether you even need NAT, or whether **VPC endpoints** cover your egress.
- **VPC endpoints:** Gateway endpoints for **S3 and DynamoDB are free** and should almost always be added to private route tables. Interface endpoints (SSM, ECR, CloudWatch, etc.) cost hourly but can avoid NAT and improve security.
- **IPv6 egress:** use an **egress-only Internet Gateway** rather than a NAT.

### 4. DNS and DHCP
- Enable both **`enable_dns_support`** and **`enable_dns_hostnames`** explicitly. They're easy to forget and many services (RDS endpoints, ECS service discovery, VPC endpoints) depend on them.
- Know that the VPC DNS resolver sits at **`.2`** of the VPC CIDR (e.g. `10.0.0.2`).
- If you need custom DNS, plan **DHCP option sets** and **Route 53 private hosted zones** — not something you add casually later.

### 5. Security posture
- **The default security group is a trap** — it allows all traffic from itself by default. Never attach it; create explicit SGs with least-privilege rules per tier (ALB → app → DB), and reference SG IDs rather than CIDRs.
- **Security Groups are stateful** (return traffic allowed automatically); **NACLs are stateless** and require both inbound and outbound rules. I strongly prefer to leave the default NACL open and do all filtering in SGs unless a compliance requirement forces NACLs.
- **No `0.0.0.0/0` on management ports** unless it's a public load balancer on 443. Prefer **SSM Session Manager** over a bastion host with SSH open to the world — no public subnet needed.
- Enable **VPC Flow Logs** (to S3 is cheaper than CloudWatch for long retention). They cost money on ingest, so decide the destination and retention deliberately.
- Consider **GuardDuty** and AWS Config rules for runtime/compliance detection — later stage, but know they exist.

### 6. Tagging and naming — treat as code requirements
- Every resource gets a **`Name`** tag following a convention, e.g. `proj-env-vpc` / `proj-dev-public-1a`.
- Add ownership and cost tags: `Environment`, `Project`, `Owner`, `ManagedBy=terraform`, `CostCenter`.
- Use the provider's **`default_tags`** block so you never forget — and accept that some resources (like `aws_vpc`'s own tags) need care around duplicates.
- Tags are how you find, cost-allocate, and audit resources. Untagged resources are effectively lost in a real account.

### 7. Terraform-specific concerns
- **VPCs are stateful and foundational.** Recreating one destroys subnets, ENIs, RDS, and everything attached. On production VPCs add `lifecycle { prevent_destroy = true }` and review `plan` shows `0 to destroy` before every apply.
- **Remote state with locking is non-negotiable** once other things depend on this VPC. S3 + native S3 locking (or DynamoDB) and state encryption.
- **Separate the foundation from workloads:** one root/module for the network, other stacks consume `vpc_id` via outputs or `terraform_remote_state`/SSM parameter. Don't put the VPC and the apps in one giant state.
- **Pin versions:** `required_version` for Terraform, `~>` for the AWS provider. Match environments by folder (`envs/dev`, `envs/prod`), not just workspaces.
- **Validate inputs:** variable `description` and `validation` for CIDR, AZ count, etc.
- **Don't create a VPC per environment by copy-paste** — write one reusable module, instantiate it with inputs.
- **Naming collisions:** `aws_vpc` has a `cidr_block` that's immutable; be deliberate. And `enable_dns_hostnames`/`enable_dns_support` defaults changed historically — set them explicitly.

### 8. Connectivity (if it's not a lone VPC)
- If this VPC must reach on-prem or other VPCs, design for **VPC Peering**, **Transit Gateway**, **Site-to-Site VPN**, or **Direct Connect** up front — and consider **AWS VPC IPAM** to centrally manage non-overlapping ranges.
- Avoid peering meshes; **hub-and-spoke via Transit Gateway** is the scalable shape.

### 9. Limits and operational facts
- Default quota is **5 VPCs per region** (soft, raisable). Mature orgs often consolidate into fewer VPCs rather than per-app VPCs.
- **AWS's default VPC** in each region is convenient for tests but I would not build production on it — it's pre-wired, broadly open, and unmanaged. Know it exists and whether you intend to leave it.
- **Cost reality check:** a VPC itself is free; NAT Gateways, Interface endpoints, Flow Logs ingestion, cross-AZ data transfer (~$0.01/GB each direction), and public IPv4 addresses are what show up on the bill. In dev, one NAT or zero NAT + endpoints is often enough.

### 10. Mindset
- **Design the VPC as immutable infrastructure**: encode it in a module, change it via PR, review the plan, and let CI apply. Manual console changes to a Terraform-managed VPC create drift you'll pay for later.
- **Blast radius:** network changes hit every workload above them. Do them in small, reviewed steps — never `apply` a restructuring during business hours without a rollback plan.

---

### Where your current `vpc/` sits against all this
Right now you have the seed — `aws_vpc.main` with `cidr_block = var.cidr_block`. What's missing before I'd call it a real VPC, in the order I'd add it:

1. **Guardrails first:** install Terraform, `git init`, `.gitignore` for state and `.terraform/`, `required_version`, then `validate` + `plan` (remote backend later).
2. **Make the VPC itself solid:** `tags` (via `default_tags`), explicit `enable_dns_support` / `enable_dns_hostnames`, `description` on `cidr_block`, and outputs `vpc_id` + `cidr_block`.
3. **Then the network:** VPC ID → IGW + public subnets across 2 AZs → route tables/associations → private subnets → NAT → endpoints. One step per plan, reviewed each time.
4. **Then production hygiene:** remote state + locking, `envs/dev` + `envs/prod`, `tflint` / scanner, CI plan-only check.

Which of these do you want to dig into next — the **subnet/routing layout** (IGW, NAT, route tables), or the **guardrails + tagging + outputs** pass on the code you already have?
