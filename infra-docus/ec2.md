### **Provisioning EC2 Instances & Security Groups Documentation**

#### **1. Key Concepts & Prerequisites**

- In AWS, virtual compute nodes are called **EC2 instances** (Elastic Compute Cloud), while **Security Groups** serve as virtual firewalls to control inbound and outbound network traffic.
- Before creating any virtual machines, two foundational prerequisites must be provisioned: **Security Groups** for each application layer and an **SSH Key Pair** for remote authentication.

---

#### **2. Security Groups Configuration**

Security groups are declared using the official Terraform Registry module `terraform-aws-modules/security-group/aws` (version `4.17.1`) to manage traffic rules modularly:

- **Auth Service Security Group (`auth-service`)**: Configured with an ingress rule allowing TCP traffic on **Port 8080** from the VPC CIDR block, and an egress rule allowing all outbound connections.
- **UI Service Security Group (`ui-service`)**: Configured with an ingress rule allowing TCP traffic on **Port 3000** from the VPC CIDR block, and an egress rule allowing all outbound connections.
- **Weather Service Security Group (`weather-service`)**: Configured with an ingress rule allowing TCP traffic on **Port 5000** from the VPC CIDR block, and an egress rule allowing all outbound connections.
- **SSH Security Group (`ssh-service`)**: Configured with an ingress rule allowing SSH access on **Port 22** from `0.0.0.0/0` (any IP range) to enable administrative SSH connectivity.

---

#### **3. Key Pair Provisioning**

- An SSH public key (generated locally via `ssh-keygen`) is imported into AWS using the native `aws_key_pair` resource named **`devops`** with `key_name = "devops-key"`.
- AWS injects this public key into provisioned instances, allowing secure access using the matching local private key.

---

#### **4. EC2 Instances Provisioning**

Instances are provisioned using the official Terraform Registry module `terraform-aws-modules/ec2-instance/aws`. Common parameters—such as the **Ubuntu AMI ID** for `eu-west-1` and the **`t3.micro`** instance type—are centralized in Terraform `locals`. Multiple security groups can be attached to a single instance via `vpc_security_group_ids`:

- **Auth Instance (`auth-instance`)**: Placed in the **first private subnet** using `element(module.vpc.private_subnets, 0)` and associated with both the Auth Service SG and the SSH SG.
- **UI Instance (`ui-instance`)**: Placed in the **second private subnet** and associated with the UI Service SG and the SSH SG.
- **Weather Instance (`weather-instance`)**: Placed in the **third private subnet** and associated with the Weather Service SG and the SSH SG.
- **Bastion Host / Jump Server (`bastion-instance`)**: Placed in the **first public subnet** and attached strictly to the SSH SG, serving as an SSH proxy/tunnel to reach instances in private subnets.

---

#### **5. Deployment Commands**

To deploy the infrastructure, run the following sequence in your command line:

1. `terraform init` — Downloads any newly declared registry modules.
2. `terraform plan -out plan` — Generates and saves an execution plan.
3. `terraform apply plan` — Applies the exact saved execution plan to create the resources on AWS.

---

### **Architecture Diagram**

```mermaid
flowchart TD
    Internet(("Public Internet"))

    subgraph VPC["AWS VPC"]
        direction TB

        subgraph PublicSubnet["Public Subnet 1"]
            Bastion["Bastion Host<br>(t3.micro)"]
            SG_SSH["SSH SG<br>Port 22 from 0.0.0.0/0"]
            Bastion --- SG_SSH
        end

        subgraph PrivateSubnet1["Private Subnet 1"]
            AuthEC2["Auth Service<br>(t3.micro)"]
            SG_Auth["Auth SG: 8080<br>+ SSH SG: 22"]
            AuthEC2 --- SG_Auth
        end

        subgraph PrivateSubnet2["Private Subnet 2"]
            UIEC2["UI Service<br>(t3.micro)"]
            SG_UI["UI SG: 3000<br>+ SSH SG: 22"]
            UIEC2 --- SG_UI
        end

        subgraph PrivateSubnet3["Private Subnet 3"]
            WeatherEC2["Weather Service<br>(t3.micro)"]
            SG_Weather["Weather SG: 5000<br>+ SSH SG: 22"]
            WeatherEC2 --- SG_Weather
        end
    end

    Internet -->|"SSH / 22"| Bastion
    Bastion -->|"SSH Tunnel / 22"| AuthEC2
    Bastion -->|"SSH Tunnel / 22"| UIEC2
    Bastion -->|"SSH Tunnel / 22"| WeatherEC2

```

🛠️ Would you like me to generate a full, ready-to-use `main.tf` code file based on this architecture so you can review or test it directly?

---

## Mentor security review notes (production alternatives)

> The lab notes above are preserved as-is. These are the changes I'd make before using this pattern in anything real. Full checklist: `docs/SECURITY_GROUPS_CONSIDERATIONS.md`.

- **SSH from `0.0.0.0/0` on port 22 (`ssh-service`)** — never do this outside a throwaway lab. Scanners flag it immediately. Prefer **SSM Session Manager** (no inbound ports, no key pair, auditable sessions). If SSH is truly required, restrict the source to your own IP `/32` or a VPN/bastion CIDR, and never commit the all-open rule as the standard.
- **Bastion host + `aws_key_pair` for admin access** — legacy now that SSM exists. If a bastion is unavoidable, it needs MFA, patching, session logging, and restricted source ranges; otherwise replace the whole SSH-tunnel chain with an IAM role (`AmazonSSMManagedInstanceCore`) and `aws ssm start-session`.
- **App ports open to the whole VPC CIDR (`8080`, `3000`, `5000` from `10.0.0.0/16`)** — too broad; that includes the public subnets. Allow ingress only from the caller's security group (e.g. `alb` SG → `app` SG) or the specific peer SG that needs it.
- **SSH SG attached to every private instance** — if those instances only need app traffic, the extra SG adds nothing except risk; in the lab it's there so the bastion can tunnel in over 22. With SSM you drop both the SG and the tunnel rules.
- **Egress "allow all"** — acceptable as a starting point, but declare egress explicitly in Terraform (Terraform removes AWS's default allow-all egress on `aws_security_group` unless you define it). For private instances, 443 to NAT/endpoints is usually enough; don't paste `0.0.0.0/0` reflexively.
- **`terraform-aws-modules/security-group/aws` pinned at `4.17.1`** — that major is old; the module is at 5.x now. Move to a maintained release (or use plain `aws_security_group` resources while learning). The module doesn't make unsafe inputs like `0.0.0.0/0:22` safe.
- **Related EC2 notes:** hardcoded Ubuntu AMI ID for `eu-west-1` inside `locals` is region-specific and goes stale — prefer a `data "aws_ami"` (with `owners`, `most_recent` and architecture filters) or the public SSM parameter, and pair `arm64` AMIs with Graviton instance types. See `docs/EC2_CONSIDERATIONS.md`.
