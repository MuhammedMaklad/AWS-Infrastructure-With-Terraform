locals {
  ssh_port        = 22
  https_port      = 443
  dns_port        = 53
  postgresql_port = 5432

  # Single source of truth for service ports
  services = {
    auth    = 8080
    ui      = 3000
    weather = 5000
  }

  # service-to-service flows: caller => callee on callee's port
  app_flows = {
    "ui-to-auth"    = { from = "ui", to = "auth", port = 8080 }
    "ui-to-weather" = { from = "ui", to = "weather", port = 5000 }
  }

  # Service allowed to reach RDS on 5432
  db_clients = ["auth", "weather"]
}

# ---------------------------------------------------------------- Security groups

resource "aws_security_group" "bastion" {
  name_prefix = "${var.name_prefix}-bastion-"
  description = "Bastion: SSH from admin only"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name_prefix}-bastion-sg" }
}

resource "aws_security_group" "service" {
  for_each    = local.services
  name_prefix = "${var.name_prefix}-${each.key}-"
  description = "${each.key} service security group"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name_prefix}-${each.key}-sg" }
}

# ---------------------------------------------------------------- Bastion rules

resource "aws_vpc_security_group_ingress_rule" "bastion_ssh" {
  description       = "Admin SSH from a single IP"
  security_group_id = aws_security_group.bastion.id
  ip_protocol       = "tcp"
  from_port         = local.ssh_port
  to_port           = local.ssh_port
  cidr_ipv4         = var.admin_cidr
}

resource "aws_vpc_security_group_egress_rule" "bastion_ssh_to_services" {
  for_each                     = local.services
  description                  = "SSH to ${each.key} (lab only — remove once using SSM)"
  security_group_id            = aws_security_group.bastion.id
  ip_protocol                  = "tcp"
  from_port                    = local.ssh_port
  to_port                      = local.ssh_port
  referenced_security_group_id = aws_security_group.service[each.key].id
}

resource "aws_vpc_security_group_egress_rule" "bastion_to_services_app" {
  for_each                     = local.services
  description                  = "Debug ${each.key} on :${each.value} from bastion"
  security_group_id            = aws_security_group.bastion.id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
  referenced_security_group_id = aws_security_group.service[each.key].id
}

resource "aws_vpc_security_group_egress_rule" "bastion_https_out" {
  description       = "HTTPS out (updates / SSM)"
  security_group_id = aws_security_group.bastion.id
  ip_protocol       = "tcp"
  from_port         = local.https_port
  to_port           = local.https_port
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "bastion_dns_udp" {
  description       = "DNS to VPC resolver (UDP)"
  security_group_id = aws_security_group.bastion.id
  ip_protocol       = "udp"
  from_port         = local.dns_port
  to_port           = local.dns_port
  cidr_ipv4         = var.vpc_cidr
}

resource "aws_vpc_security_group_egress_rule" "bastion_dns_tcp" {
  description       = "DNS to VPC resolver (TCP)"
  security_group_id = aws_security_group.bastion.id
  ip_protocol       = "tcp"
  from_port         = local.dns_port
  to_port           = local.dns_port
  cidr_ipv4         = var.vpc_cidr
}

# ---------------------------------------------------------------- Service rules

# SSH from bastion into each private instance (lab practice only)
resource "aws_vpc_security_group_ingress_rule" "ssh_from_bastion" {
  for_each                     = local.services
  description                  = "SSH tunnel from bastion (lab only)"
  security_group_id            = aws_security_group.service[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = local.ssh_port
  to_port                      = local.ssh_port
  referenced_security_group_id = aws_security_group.bastion.id
}

# Bastion may reach each service on its own port
resource "aws_vpc_security_group_ingress_rule" "service_from_bastion" {
  for_each                     = local.services
  description                  = "${each.key} on :${each.value} from bastion"
  security_group_id            = aws_security_group.service[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
  referenced_security_group_id = aws_security_group.bastion.id
}

# Service-to-service traffic (UI -> auth, UI -> weather)
resource "aws_vpc_security_group_ingress_rule" "app_ingress" {
  for_each                     = local.app_flows
  description                  = "${each.value.from} -> ${each.value.to} :${each.value.port}"
  security_group_id            = aws_security_group.service[each.value.to].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  referenced_security_group_id = aws_security_group.service[each.value.from].id
}

resource "aws_vpc_security_group_egress_rule" "app_egress" {
  for_each                     = local.app_flows
  description                  = "${each.value.from} -> ${each.value.to} :${each.value.port}"
  security_group_id            = aws_security_group.service[each.value.from].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
  referenced_security_group_id = aws_security_group.service[each.value.to].id
}

# HTTPS out to NAT (updates, SSM agent)
resource "aws_vpc_security_group_egress_rule" "services_https_out" {
  for_each          = aws_security_group.service
  description       = "HTTPS out (NAT -> updates / SSM)"
  security_group_id = each.value.id
  ip_protocol       = "tcp"
  from_port         = local.https_port
  to_port           = local.https_port
  cidr_ipv4         = "0.0.0.0/0"
}

# DNS to the VPC resolver
resource "aws_vpc_security_group_egress_rule" "services_dns_udp" {
  for_each          = aws_security_group.service
  description       = "DNS to VPC resolver (UDP)"
  security_group_id = each.value.id
  ip_protocol       = "udp"
  from_port         = local.dns_port
  to_port           = local.dns_port
  cidr_ipv4         = var.vpc_cidr
}

resource "aws_vpc_security_group_egress_rule" "services_dns_tcp" {
  for_each          = aws_security_group.service
  description       = "DNS to VPC resolver (TCP)"
  security_group_id = each.value.id
  ip_protocol       = "tcp"
  from_port         = local.dns_port
  to_port           = local.dns_port
  cidr_ipv4         = var.vpc_cidr
}


#### DB Security Group
resource "aws_security_group" "db" {
  vpc_id      = var.vpc_id
  name_prefix = "${var.name_prefix}-db-"
  description = "RDS Postgresql - application access only"
  tags = {
    Name = "${var.name_prefix}-db-sg"
  }
}
resource "aws_vpc_security_group_ingress_rule" "db_from_services" {
  for_each                     = toset(local.db_clients)
  description                  = "${each.key} -> PostgreSQL :${local.postgresql_port}"
  security_group_id            = aws_security_group.db.id
  ip_protocol                  = "tcp"
  to_port                      = local.postgresql_port
  from_port                    = local.postgresql_port
  referenced_security_group_id = aws_security_group.service[each.key].id
}
