# Network ACLs are a stateless second layer under the security groups.
# They are kept coarse on purpose (tier-to-tier), with the fine-grained
# port rules living in the security groups.

locals {
  ephemeral_from = 1024
  ephemeral_to   = 65535
}

# ---------------------------------------------------------------------------
# Public tier: HTTP/HTTPS in from anywhere, return traffic, and anything
# from inside the VPC (NAT gateways forward private-subnet traffic).
# ---------------------------------------------------------------------------
resource "aws_network_acl" "public" {
  count = var.create_public_subnets ? 1 : 0

  vpc_id     = aws_vpc.this.id
  subnet_ids = aws_subnet.public[*].id

  tags = merge(local.common_tags, { Name = "${var.name}-public-nacl" })
}

resource "aws_network_acl_rule" "public_in_https" {
  count = var.create_public_subnets ? 1 : 0

  network_acl_id = aws_network_acl.public[0].id
  rule_number    = 100
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 443
  to_port        = 443
}

resource "aws_network_acl_rule" "public_in_http" {
  count = var.create_public_subnets ? 1 : 0

  network_acl_id = aws_network_acl.public[0].id
  rule_number    = 110
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 80
  to_port        = 80
}

resource "aws_network_acl_rule" "public_in_ephemeral" {
  count = var.create_public_subnets ? 1 : 0

  network_acl_id = aws_network_acl.public[0].id
  rule_number    = 120
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = local.ephemeral_from
  to_port        = local.ephemeral_to
}

resource "aws_network_acl_rule" "public_in_vpc" {
  count = var.create_public_subnets ? 1 : 0

  network_acl_id = aws_network_acl.public[0].id
  rule_number    = 130
  egress         = false
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = var.cidr_block
}

resource "aws_network_acl_rule" "public_in_udp_ephemeral" {
  count = var.create_public_subnets ? 1 : 0

  network_acl_id = aws_network_acl.public[0].id
  rule_number    = 140
  egress         = false
  protocol       = "udp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = local.ephemeral_from
  to_port        = local.ephemeral_to
}

resource "aws_network_acl_rule" "public_out_all" {
  count = var.create_public_subnets ? 1 : 0

  network_acl_id = aws_network_acl.public[0].id
  rule_number    = 100
  egress         = true
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
}

# ---------------------------------------------------------------------------
# Private tier: traffic from the VPC and trusted networks (peer VPC, on-prem
# over VPN), plus return traffic for connections the nodes open outbound.
# ---------------------------------------------------------------------------
resource "aws_network_acl" "private" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = aws_subnet.private[*].id

  tags = merge(local.common_tags, { Name = "${var.name}-private-nacl" })
}

resource "aws_network_acl_rule" "private_in_trusted" {
  for_each = { for i, c in concat([var.cidr_block], var.trusted_cidrs) : tostring(i) => c }

  network_acl_id = aws_network_acl.private.id
  rule_number    = 100 + tonumber(each.key) * 10
  egress         = false
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = each.value
}

resource "aws_network_acl_rule" "private_in_tcp_return" {
  network_acl_id = aws_network_acl.private.id
  rule_number    = 200
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = local.ephemeral_from
  to_port        = local.ephemeral_to
}

resource "aws_network_acl_rule" "private_in_udp_return" {
  network_acl_id = aws_network_acl.private.id
  rule_number    = 210
  egress         = false
  protocol       = "udp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = local.ephemeral_from
  to_port        = local.ephemeral_to
}

resource "aws_network_acl_rule" "private_out_all" {
  network_acl_id = aws_network_acl.private.id
  rule_number    = 100
  egress         = true
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
}

# ---------------------------------------------------------------------------
# Database tier: PostgreSQL only, and only from the private (app) tier and
# explicitly trusted networks. Everything else is dropped by the implicit
# deny at the end of the NACL.
# ---------------------------------------------------------------------------
resource "aws_network_acl" "database" {
  count = var.create_database_subnets ? 1 : 0

  vpc_id     = aws_vpc.this.id
  subnet_ids = aws_subnet.database[*].id

  tags = merge(local.common_tags, { Name = "${var.name}-database-nacl" })
}

locals {
  db_allowed_sources = var.create_database_subnets ? concat(local.private_cidrs, var.database_trusted_cidrs) : []
}

resource "aws_network_acl_rule" "database_in_postgres" {
  for_each = { for i, c in local.db_allowed_sources : tostring(i) => c }

  network_acl_id = aws_network_acl.database[0].id
  rule_number    = 100 + tonumber(each.key) * 10
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = each.value
  from_port      = 5432
  to_port        = 5432
}

resource "aws_network_acl_rule" "database_out_return" {
  for_each = { for i, c in local.db_allowed_sources : tostring(i) => c }

  network_acl_id = aws_network_acl.database[0].id
  rule_number    = 100 + tonumber(each.key) * 10
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = each.value
  from_port      = local.ephemeral_from
  to_port        = local.ephemeral_to
}

# Multi-AZ replication between database subnets.
resource "aws_network_acl_rule" "database_in_self" {
  for_each = var.create_database_subnets ? { for i, c in local.database_cidrs : tostring(i) => c } : {}

  network_acl_id = aws_network_acl.database[0].id
  rule_number    = 300 + tonumber(each.key) * 10
  egress         = false
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = each.value
}

resource "aws_network_acl_rule" "database_out_self" {
  for_each = var.create_database_subnets ? { for i, c in local.database_cidrs : tostring(i) => c } : {}

  network_acl_id = aws_network_acl.database[0].id
  rule_number    = 300 + tonumber(each.key) * 10
  egress         = true
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = each.value
}
