# Considerations when creating route tables

A route table is where your VPC design actually becomes behavior. A subnet's "public" or "private" label means nothing until a route table says where `0.0.0.0/0` goes. Getting these right is the difference between a working VPC and a security incident, so treat them as first-class design objects — not boilerplate.

### 1. Understand the rules before you write one
- **Every VPC has a main route table.** Any subnet without an explicit association silently uses it. That's dangerous — a subnet you forgot to associate could get whatever the main table allows. Best practice: explicitly associate **every** subnet, and consider making the main table the *isolated* one (no internet route) so unassociated subnets default to safe.
- **One route table per subnet** (a subnet can have exactly one; a route table can serve many subnets).
- **The `local` route for the VPC CIDR always exists** and can't be deleted — that's how subnets talk to each other. You cannot remove it; be aware that peering with overlapping CIDRs still won't work.
- **Longest prefix match wins.** A specific route (`10.1.0.0/16`) beats `0.0.0.0/0`. Static routes beat propagated ones for the same prefix. Blackhole routes (target deleted) drop traffic silently.
- **Route tables are stateless** — they don't inspect or remember connections. Security filtering is still security groups/NACLs.

### 2. Design by routing policy, not by subnet
Group subnets that share the same routing intent into one table:

| Table | Associated subnets | Routes |
|---|---|---|
| Public RT | all public subnets (all AZs) | `local` + `0.0.0.0/0 → IGW` |
| Private RT (per AZ if per-AZ NAT) | private subnets | `local` + `0.0.0.0/0 → NAT` |
| Isolated RT | database / internal subnets | `local` only — no internet |

- **Public:** one route table across all 3 public AZs is fine — an IGW is regionally attached and HA, no per-AZ public tables needed.
- **Private:** with **one NAT** (what your code currently has), one shared private table pointing to `aws_nat_gateway.natgw` is acceptable for dev/learning. For production, **one private table per AZ**, each pointing to the NAT in its own AZ — otherwise cross-AZ data charges and an AZ failure takes all egress down.
- **Isolated:** no default route. Never put `0.0.0.0/0 → IGW` on a private/isolated table — that single line exposes your whole tier to the internet.

### 3. Terraform-specific mechanics
- Resources: `aws_route_table`, `aws_route`, `aws_route_table_association`.
- **Prefer standalone `aws_route` resources over inline `route {}` blocks** — easier to review, and avoids conflicts if someone later adds another route for the same table. **Never mix inline routes and `aws_route` for the same table** — they fight.
- Use references so Terraform orders correctly: `gateway_id = aws_internet_gateway.igw.id`, `nat_gateway_id = aws_nat_gateway.natgw.id`. The private route must reference the NAT; the NAT references its subnet/EIP — that chain gives you correct creation order. Adding `depends_on = [aws_internet_gateway.igw]` (you already have it on the NAT) covers the gateway.
- **Do not manually add routes for a gateway VPC endpoint.** Pass `route_table_ids` to `aws_vpc_endpoint`; Terraform manages those routes. Adding a duplicate `aws_route` for the same prefix list causes conflicts.
- Association resources: `aws_route_table_association` per subnet. Watch `plan` output: changing an association is in-place, but changing a route table's VPC/other immutable fields forces replacement — usually fine, but for a public table replacement, expect a brief egress blip.
- Changing only a route target (`aws_route`) is in-place — that's how you'd graduate from 1 NAT to 3 later without rebuilding subnets, though the NAT replacement itself is disruptive.

### 4. Things people forget
- **IPv6:** if the VPC is dual-stack, you also need a `::/0 → egress_only_gateway` route on private tables and `::/0 → igw` on public. NAT Gateway does not carry IPv6.
- **Peering / TGW / VPN:** remote CIDRs need their own routes (`vpc_peering_connection_id`, `transit_gateway_id`, `gateway_id = vgw`). Propogated routes from VPN/TGW can come via `propagating_vgws` or route propagation instead of static entries — pick one approach, not both.
- **Gateway endpoints (S3/DynamoDB):** routes are added by the endpoint resource, as above.
- **Default quotas:** route tables per VPC and routes per table have soft limits (roughly 200 tables / 50 static routes per table by default) — not a problem now, but relevant if you use per-subnet tables.
- **Tag every route table with a `Name`** (`proj-dev-public-rt`, `proj-dev-private-rt-1a`) so ops can identify them in the console and billing.

### 5. Security and operations
- **Route tables are high-blast-radius.** A one-line change can expose or blackhole a tier. Never edit them manually in the console — codify, PR, and read the `plan`.
- **Verify after apply:** `aws ec2 describe-route-tables --route-table-ids <id>` (or the console) plus a real test: reach the internet from an instance in each private subnet (e.g. `curl https://checkip.amazonaws.com` — should show your NAT EIP) and confirm public subnets can reach the internet directly. For troubleshooting, use **VPC Reachability Analyzer**; for audit, examine VPC Flow Logs.
- **Outputs:** expose `public_route_table_id` and `private_route_table_ids` from the module so other stacks/tests can reference or assert on them.

### 6. Where your code stands right now

You have the right ingredients for routing (`igw`, `natgw` with EIP, public/private subnets), but **zero route tables**, so nothing routes yet. Also still pending from before: `data.aws_availability_zones.zones[...]` should be `.names[...]` (the validate blocker), plus missing tags/DNS settings.

The minimal next shape for your current dev topology (`main.tf`), in words:

1. `aws_route_table "public"` → `aws_route "public_internet"` (`0.0.0.0/0 → igw`) → 3 × `aws_route_table_association` for `public1..3`.
2. `aws_route_table "private"` → `aws_route "private_nat"` (`0.0.0.0/0 → natgw`) → 3 × associations for `private1..3`.
3. Tags on both tables; later outputs; then `terraform validate` + `plan` before any apply.
4. When you move to production: add 2 more EIPs + NATs (one per AZ) and split the private table into 3, each associated with its same-AZ subnet.

**Mentor's bottom line:** a NAT gateway is only as good as the private route tables pointing at it, and a public subnet is only public because of its route table — so design the tables by tier and AZ first, then attach resources to them.
