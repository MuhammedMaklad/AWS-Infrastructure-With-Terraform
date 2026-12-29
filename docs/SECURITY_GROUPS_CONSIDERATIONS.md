# Considerations when creating Security Groups

Security groups are the primary network control at the instance/ENI level in AWS. Before writing a single SG, write a small table of "who talks to whom on which port" — then encode exactly that. The notes below are the checklist I apply on every review.

### 1. How SGs actually behave (the mental model)
- A security group is a **stateful virtual firewall at the ENI/instance level**. It only has **allow** rules — there is no explicit deny. Anything not allowed is dropped.
- **Stateful:** return traffic for an allowed connection is automatically allowed, regardless of outbound rules. You don't open ephemeral ports for replies (that's NACLs).
- **Additive:** if an ENI has multiple SGs, the effective permission is the **union** of all their rules. You can't "subtract" with one SG.
- **Sources can be CIDRs, other SG IDs, or prefix lists.** Prefer SG references — they follow the resource's identity, not a hardcoded network range.
- **The default SG is a trap:** it allows all traffic from anything attached to itself, plus all outbound. Never use it; create dedicated SGs. (Optionally manage it later with `aws_default_security_group` to strip rules, but creating your own is the baseline.)
- **SGs only filter traffic; they are not WAF/IDS/egress domain filtering.** L7 protection is WAF/Shield; egress control per domain needs a proxy or Network Firewall.
- SGs themselves cost nothing; **VPC Flow Logs** do, and they're how you see what was accepted/rejected.

### 2. Design: one SG per role, least privilege
Think in tiers, and draw the traffic flows first:

| SG | Ingress | Egress |
|---|---|---|
| `alb` | 443 from `0.0.0.0/0` (public entry) | app port → `app` SG |
| `app` | app port **from `alb` SG only** | DB port → `db` SG; 443 to NAT/endpoints |
| `db` | DB port **from `app` SG only** | none needed (or minimal) |
| `bastion` | only if you must — see §5 | restricted |

Rules I apply every time:
- **No `0.0.0.0/0` on management ports** (22, 3389, 5432, 6379…). No public DB SGs.
- **Don't open app ports to the whole VPC CIDR** when only one caller tier should reach them (`10.0.0.0/16` is still too broad — that's every subnet in the VPC including public ones).
- **Port-specific, protocol-specific rules**, not "all traffic" / `-1`.
- **Explicit egress.** AWS creates an allow-all egress rule by default, but when `aws_security_group` is created by Terraform with no egress rules declared, Terraform removes that default — so your private instances get **no outbound at all** (no NAT, no SSM, no updates). Declare what you need: normally 443 outbound to NAT/endpoints, plus specific ports to specific tiers. Don't reflexively paste `0.0.0.0/0` egress.
- **Attachment matters:** an SG enforces nothing until it's attached to an instance/ENI, and attaching several SGs is additive (union of rules). Attach the right role-specific SGs to the right resources and avoid attaching the same SSH SG to everything.
- **IPv6:** separate `ipv6_cidr_blocks`; never `::/0` on admin ports.
- **Naming/tags/descriptions:** `Name` like `dev-app-sg`, `description = "Allow ALB to app on 8080"` on the SG and on every rule. Descriptions are free documentation in the console and in break-glass incidents.

### 3. Terraform mechanics & pitfalls
- **Don't mix rule styles on the same SG.** Choose one:
  - inline `ingress {}` / `egress {}` blocks inside `aws_security_group` (with `dynamic` for repeated rules), **or**
  - separate rule resources: modern `aws_vpc_security_group_ingress_rule` / `aws_vpc_security_group_egress_rule` (or legacy `aws_security_group_rule`).
  Mixing inline and separate rules causes perpetual drift/conflicts.
- **`vpc_id` and `name` changes force SG replacement** → replacement detaches the SG from ENIs, i.e. an outage. Use `name_prefix` or a stable unique name and a clear `Name` tag.
- **Reference SGs, not IDs:** `source_security_group_id = aws_security_group.alb.id`. Terraform then orders creation and you express intent.
- **Avoid dependency cycles:** if `app` allows `web` and `web` allows `app`, you can't reference both inline in the same resource; put rules in separate rule resources (or reference one direction only) so Terraform can break the cycle.
- **`revoke_rules_on_delete`** on SGs that are referenced elsewhere — otherwise deletion can fail with "resource in use".
- **Quotas are modest** (on the order of dozens of rules per SG and a handful of SGs per ENI, raisable). If you're writing loops that create hundreds of CIDR rules, stop — use prefix lists / SG references / fewer tiers.
- **State sensitivity:** SG rules apply immediately. Review `plan`; a removed rule silently denies traffic. Tag + module them like any other resource.
- **Compliance/CI:** scanners (Checkov/Trivy/tflint with AWS rules) flag `0.0.0.0/0` on 22 and unrestricted egress — wire a scanner before this grows.

### 4. Where SGs sit vs NACLs
- **SGs = instance-level, stateful, allow-only → your primary tool.**
- **NACLs = subnet-level, stateless, allow + deny → escape hatch** for a compliance need or coarse subnet isolation. You must write both directions incl. ephemeral ports; leave the default NACL open and do filtering in SGs unless forced otherwise.

### 5. Review of the SSH/bastion lab pattern (from `infra-docus/ec2.md`)
That lab documents:
- **SSH SG with `0.0.0.0/0` on port 22** → exactly the rule I'd block in any real review. Use **SSM Session Manager** instead: no inbound ports, no key pair, auditable sessions. If the lab forces SSH, restrict to your own IP `/32` temporarily and never treat the all-open rule as the pattern.
- **Bastion in a public subnet + key pair** → legacy pattern now that SSM exists; a bastion needs MFA, patching, session logging, and its own hardening budget. For learning it's okay to understand, but don't write it as the recommendation.
- **App ports 8080/3000/5000 open to the whole VPC CIDR** → tighten to the caller's SG (e.g. ALB SG → app SG). Service-to-service needs should be expressed as SG references.
- **SSH SG attached to every private instance** → if you don't have SSH rules on them, it adds nothing; attach one role-specific SG per tier.
- **Egress all** → fine as a starting point but note SSM/NAT needs 443; restrict to endpoints where possible.
- **`terraform-aws-modules/security-group/aws` pinned at v4.17.1** → old major version; the module is at 5.x now. Either move to a maintained release or — for learning — use plain `aws_security_group` resources until you understand what the module wraps. The module doesn't make bad inputs like `0.0.0.0/0` on 22 safe.

**Mentor's bottom line:** before writing a single SG, write the table of who talks to whom on which port. Then each SG gets exactly those rules as ingress, sourced from the other party's SG, with explicit and minimal egress and zero public admin ports.
