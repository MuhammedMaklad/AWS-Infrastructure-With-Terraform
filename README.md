# AWS-Infrastructure-With-Terraform

Production-shaped AWS three-tier lab built with Terraform: a custom VPC across 3 AZs, public/private subnets, a single NAT gateway, hardened EC2 instances managed by SSM Session Manager, and least-privilege security groups. Designed as a learning project; notes and trade-offs live in [`docs/`](docs/).

## Architecture

```mermaid
flowchart TB
    Admin(["Admin workstation<br/>public IP /32"])
    Internet(("Internet"))

    subgraph AWS["AWS Account · us-east-1"]
        subgraph VPC["VPC 10.0.0.0/16 · DNS enabled"]
            IGW["Internet Gateway"]

            subgraph PUB["Public subnets · 10.0.4.0/24 – 10.0.6.0/24 (AZ 1–3)"]
                BASTION["bastion · t3.micro<br/>public IP · SG: bastion"]
                NAT["NAT Gateway + EIP<br/>public1"]
            end

            subgraph PRIV["Private subnets · 10.0.1.0/24 – 10.0.3.0/24 (AZ 1–3)"]
                AUTH["auth · t3.micro · :8080<br/>SG: auth"]
                UI["ui · t3.micro · :3000<br/>SG: ui"]
                WEATHER["weather · t3.micro · :5000<br/>SG: weather"]
            end

            RTPUB["Public route table<br/>0.0.0.0/0 → IGW"]
            RTPRIV["Private route table<br/>0.0.0.0/0 → NAT"]
            SSM["IAM instance profile<br/>AmazonSSMManagedInstanceCore"]
        end

        S3[("S3 remote state<br/>vpc/dev/terraform.tfstate")]
    end

    Admin -- "SSH TCP 22 (optional)" --> Internet
    Internet --> IGW
    IGW --> BASTION
    PUB -. "associated" .-> RTPUB
    PRIV -. "associated" .-> RTPRIV
    RTPUB -- "0.0.0.0/0" --> IGW
    RTPRIV -- "0.0.0.0/0" --> NAT
    NAT --> IGW

    BASTION -- "SSH :22 / :8080" --> AUTH
    BASTION -- "SSH :22 / :3000" --> UI
    BASTION -- "SSH :22 / :5000" --> WEATHER
    UI -- "TCP 8080" --> AUTH
    UI -- "TCP 5000" --> WEATHER

    BASTION -- "HTTPS 443 out" --> IGW
    PRIV -- "HTTPS 443 out" --> NAT

    SSM -. "attached to all 4 instances" .-> PRIV
    SSM -. "attached" .-> BASTION

    S3 -. "state + native lock" .-> AWS
```

> **Recommended access path:** SSM Session Manager (no open ports). The bastion + SSH path is kept for lab practice and is locked to `admin_cidr` (`/32`).

## Network layout

| Subnet | CIDR | AZ | Route table | Workload |
|---|---|---|---|---|
| `private1` | `10.0.1.0/24` | AZ 1 | private → NAT | `auth` |
| `private2` | `10.0.2.0/24` | AZ 2 | private → NAT | `ui` |
| `private3` | `10.0.3.0/24` | AZ 3 | private → NAT | `weather` |
| `public1` | `10.0.4.0/24` | AZ 1 | public → IGW | `bastion`, NAT gateway |
| `public2` | `10.0.5.0/24` | AZ 2 | public → IGW | — |
| `public3` | `10.0.6.0/24` | AZ 3 | public → IGW | — |

- VPC CIDR: `10.0.0.0/16`, DNS hostnames and DNS support enabled.
- Single NAT gateway in `public1` with an EIP — cost-saving **dev** choice. Production should deploy one NAT per AZ.

## Modules

| Module | Path | Creates |
|---|---|---|
| `vpc` | `modules/vpc` | VPC, 6 subnets, IGW, EIP + NAT gateway, public/private route tables, associations |
| `security_groups` | `modules/security_groups` | Bastion SG + one SG per service, standalone ingress/egress rules, port definitions in `locals.services` |
| `ec2` | `modules/ec2` | AMI lookup, 4 × `t3.micro` instances, SSM IAM role/profile, hardened instance settings |

The root `main.tf` wires module outputs: `vpc_id` and `vpc_cidr` feed `security_groups`; subnet IDs and SG IDs feed `ec2`.

## Traffic flows & security

| Source | Destination | Port | Enforced by |
|---|---|---|---|
| Admin IP `/32` | bastion | TCP 22 | `bastion_ssh` ingress |
| Bastion | auth / ui / weather | TCP 22 | `ssh_from_bastion` + `bastion_ssh_to_services` |
| Bastion | auth / ui / weather | TCP 8080 / 3000 / 5000 | `service_from_bastion` + `bastion_to_services_app` |
| ui | auth | TCP 8080 | `app_ingress` / `app_egress` |
| ui | weather | TCP 5000 | `app_ingress` / `app_egress` |
| All instances | Internet | TCP 443 | HTTPS egress (NAT for private, IGW for bastion) |
| All instances | VPC resolver | UDP/TCP 53 | DNS egress limited to `vpc_cidr` |

Hardening applied in `modules/ec2`:
- IMDSv2 required (`http_tokens = "required"`, hop limit 1)
- Encrypted `gp3` root volume (20 GB)
- SSM instance profile via `AmazonSSMManagedInstanceCore` — no SSH keys required
- Private services have no public IPs; only the bastion gets `associate_public_ip_address = true`

## Variables

| Variable | Default / value | Notes |
|---|---|---|
| `name_prefix` | `dev` | Prefix for names and `Environment` tag |
| `admin_cidr` | `156.201.11.237/32` | **Update when your public IP changes**; validated as `/32`, never `0.0.0.0/0` |
| `key_name` | `null` | Optional EC2 key pair; only needed for SSH |
| `cidr_block` | `10.0.0.0/16` | VPC CIDR |
| `private_subnet_1_cidr` … `3` | `10.0.1.0/24` … `10.0.3.0/24` | Private subnets, AZ order |
| `public_subnet_1_cidr` … `3` | `10.0.4.0/24` … `10.0.6.0/24` | Public subnets, AZ order |

Common tags (`ManagedBy = terraform`, `Project = terraform-master-aws`) are applied through the AWS provider's `default_tags`.

## Outputs

| Output | Description |
|---|---|
| `vpc_id` | VPC ID |
| `instance_ids` | Map of role → instance ID (`auth`, `ui`, `weather`, `bastion`) |
| `private_ips` | Map of role → private IP |
| `bastion_public_ip` | Public IP of the bastion |
| `service_sg_ids` | Map of service → security group ID |

## Deployment

Requirements: Terraform ≥ 1.11, AWS credentials configured, AWS CLI + Session Manager plugin (for SSM access).

```bash
# 1. One-time: create the S3 state bucket (separate state)
cd terraform-bootstrap
terraform init
terraform apply
# note the `bucket` output

# 2. Root stack: attach the backend and deploy
cd ..
terraform init -backend-config="bucket=<bucket-name-from-bootstrap>"
terraform fmt -recursive -check
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

State lives in S3 with native locking (`use_lockfile = true`, no DynamoDB table).

### Access

```bash
# Recommended: Session Manager (no inbound ports needed)
aws ssm start-session --target <instance-id>

# Optional lab SSH (requires key_name set and admin_cidr = your IP/32)
ssh -i <key>.pem ec2-user@<bastion_public_ip>
ssh -J ec2-user@<bastion_public_ip> ec2-user@<private-ip>
```

### Cleanup

```bash
terraform destroy
```

This removes the VPC, instances, and NAT gateway. The S3 state bucket created by `terraform-bootstrap` is separate and must be cleaned up manually if no longer needed.

## Design decisions & known limits

- **S3 native locking** over DynamoDB lock table — simpler and supported from Terraform 1.11+.
- **SSM first, SSH second** — any future exposure of port 22 to `0.0.0.0/0` is a regression; keep `admin_cidr` at `/32`.
- **Standalone SG rule resources** (`aws_vpc_security_group_ingress_rule` / `_egress_rule`) instead of inline rules — avoids the classic "authoritative rule wipes other rules" problem.
- **SG-reference ingress** (bastion/service SGs) instead of VPC-wide CIDR rules.
- **Single NAT gateway** — acceptable for a dev lab, not HA. One NAT per AZ for production.
- **No ALB, ASG, or application deployment** yet — EC2 instances are provisioned but apps are not installed; the next layer would be ALB + launch templates/ASG or ECS.
- **Shared SSM IAM role** across instances — split per service and scope policies down for production.
- **Open HTTPS egress** (`0.0.0.0/0:443`) — can be tightened with VPC endpoints / prefix lists.

## Repository layout

```text
.
├── main.tf                  # module wiring
├── variables.tf             # root inputs + validations
├── outputs.tf               # root outputs
├── provider.tf              # Terraform/provider/backend + default tags
├── terraform.tfvars         # environment values
├── modules/
│   ├── vpc/                 # network foundation
│   ├── security_groups/     # bastion + service SGs and rules
│   └── ec2/                 # instances + SSM IAM
├── terraform-bootstrap/     # one-time S3 backend bucket
├── docs/                    # deep-dive considerations per layer
└── infra-docus/             # original lab brief
```

Further reading:
- [`docs/AWS_VPC_CONSIDERATIONS.md`](docs/AWS_VPC_CONSIDERATIONS.md)
- [`docs/NAT_GATEWAY_CONSIDERATIONS.md`](docs/NAT_GATEWAY_CONSIDERATIONS.md)
- [`docs/ROUTE_TABLES_CONSIDERATIONS.md`](docs/ROUTE_TABLES_CONSIDERATIONS.md)
- [`docs/EC2_CONSIDERATIONS.md`](docs/EC2_CONSIDERATIONS.md)
- [`docs/SECURITY_GROUPS_CONSIDERATIONS.md`](docs/SECURITY_GROUPS_CONSIDERATIONS.md)
- [`docs/RDS_CONSIDERATIONS.md`](docs/RDS_CONSIDERATIONS.md)
