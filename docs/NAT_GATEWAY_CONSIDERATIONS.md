# Considerations when creating a NAT Gateway

Good — you've started adding subnets and a NAT gateway. Before we talk theory, look at what's in your `vpc/main.tf` right now, because it shapes the advice:

- `aws_nat_gateway "natgw"` only has `vpc_id = aws_vpc.main.id`. **That won't work.** `vpc_id` isn't an argument on `aws_nat_gateway` (it's an attribute AWS exports). It requires `subnet_id`, and for a public NAT an `allocation_id` from an Elastic IP. No EIP is created. `terraform validate` will catch this once Terraform is installed.
- There are **no route tables** at all, so even a valid NAT gateway would carry no traffic.
- Your AZ lookups use `data.aws_availability_zones.zones[1]`, `[2]`, `[3]` — the data source exposes `.names` and `.zone_ids`, not `.zones`; and indexing `[1]..[3]` skips the first AZ and can go out of range. Use `.names[0]`, `.names[1]`, `.names[2]`.

Now, the considerations themselves.

## 1. What a NAT Gateway actually is (and its hard requirements)
- It gives **outbound-only IPv4 internet access** to resources in private subnets. Inbound connections initiated from the internet are not allowed.
- Traffic path: **private subnet → private route table (`0.0.0.0/0` → NAT) → NAT in a public subnet → Internet Gateway → internet**.
- Requirements:
  - The NAT must sit in a **public subnet** that has a route to an **Internet Gateway** attached to the VPC.
  - A **public NAT needs an Elastic IP** (`aws_eip` with `domain = "vpc"`). A **private NAT** (`connectivity_type = "private"`) needs no EIP and is used for TGW/VPN/peering — not internet access.
  - `subnet_id` and `allocation_id` are the two key arguments; add `depends_on = [aws_internet_gateway.igw]` so the IGW exists first.
  - Private subnets must have a **route table with `0.0.0.0/0` pointing at the NAT**, associated to those subnets. No route table = no egress.
- It is **zonal**: a NAT gateway lives in one AZ. If that AZ fails, everything routed through it loses egress.
- **IPv4 only** — for IPv6 outbound use an egress-only Internet Gateway, not NAT.
- The NAT gateway has **no security group of its own** — it does not filter what leaves your network.

## 2. Design decisions you must consciously make
1. **One NAT per AZ (production) vs one NAT total (dev/cost-saving).**
   - Per-AZ NAT + one private route table per AZ → HA and no cross-AZ traffic.
   - Single NAT → cheaper, but one AZ failure breaks egress for all private subnets, and routing subnet-in-AZ-B through NAT-in-AZ-A adds cross-AZ data charges (~$0.01/GB each direction) and latency.
   - You have 3 private subnets in 3 AZs — so either 3 NAT gateways (+3 EIPs, 3 private route tables) in prod, or explicitly accept a single NAT for dev.
2. **Cost.** NAT Gateway is billed hourly + per GB processed (roughly $0.045/hr and $0.045/GB in `us-east-1` — check current pricing for your region), plus public IPv4 charges on EIPs, plus cross-AZ transfer. Three NATs run ~$100+/month before traffic. Budget for it deliberately; don't accidentally create 3 in a dev account.
3. **Can you avoid NAT altogether?** Gateway VPC endpoints for **S3 and DynamoDB are free**. Interface endpoints cover SSM, ECR, CloudWatch, Secrets Manager, etc. for hourly cost. If your private workloads mostly talk to AWS services, endpoints are cheaper and more secure than NAT. Only build NAT if you truly need general internet egress (package repos, external APIs, SaaS calls).
4. **Static egress IPs.** With NAT, all private-subnet traffic exits via the EIP(s). Partners may whitelist them — remember to give them **all** NAT EIPs in a multi-AZ setup.
5. **Limits.** A NAT gateway supports on the order of **55,000 concurrent connections per unique destination**; very chatty workloads need multiple NATs or endpoints. Elastic IP quota is commonly **5 per region** by default — 3 NATs plus other uses means requesting a quota increase early.
6. **Multi-AZ placement must match.** Put the NAT in the public subnet of the *same* AZ as the private subnet whose route table points to it.

## 3. Operations and security
- **Private subnets should still restrict egress in security groups** — NAT allows all outbound, so a compromised instance can reach anything. Consider Network Firewall or egress rules if exfiltration matters.
- **Prefer SSM Session Manager over bastions** — you don't need a public-subnet jump host just for admin access.
- **Monitoring:** enable VPC Flow Logs to S3 (cheaper long-term) for audit; CloudWatch alarms on `ErrorPortAllocation` (NAT hitting connection limits) and review `ActiveConnectionCount` / `BytesOutToDestination`.
- **Idle timeout is ~350 seconds** — long-idle TCP connections can silently drop; apps need keepalives if that hurts them.
- **Terraform lifecycle:** changing the NAT's subnet, connectivity type, or EIP **forces replacement** — for private workloads that means an egress outage in that AZ while it recreates. In production, replace one AZ at a time, review `plan` (`0 to destroy` for normal changes), and protect foundational resources from accidental destroy. Creation takes a minute or two.

## 4. What I'd add to your code, in order
1. Fix the AZ data source (`.names[0..2]`) and add VPC DNS flags + tags — validate first.
2. Create `aws_eip "nat"` (`domain = "vpc"`, tagged).
3. Fix `aws_nat_gateway "natgw"`: `subnet_id = aws_subnet.public1.id`, `allocation_id = aws_eip.nat.id`, `connectivity_type = "public"`, `depends_on = [aws_internet_gateway.igw]`, remove `vpc_id`.
4. Create a public route table with `0.0.0.0/0 → aws_internet_gateway.igw` and associate all 3 public subnets.
5. Create private route table(s) with `0.0.0.0/0 → aws_nat_gateway.natgw` and associate private subnets. Decide now: **one NAT (dev shortcut) or one per AZ (prod-correct)** — don't mix.
6. Output `nat_gateway_id` / `nat_public_ips` for consumers.
7. Run `terraform validate` and `terraform plan` before every step.

**Mentor's bottom line:** the NAT isn't the hard part — placement, the route tables on both sides, and the HA-vs-cost decision are. A NAT without its public route table + IGW route and private route table associations is just a paid resource doing nothing.

Want me to sketch the exact resource graph and reference wiring for the two layouts — **3 NATs (prod)** vs **1 NAT (dev)** — so you can compare them before you write it?
