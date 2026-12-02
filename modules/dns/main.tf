# ---------------------------------------------------------------------------
# Private hosted zone shared by every VPC in the platform. Workloads use
# stable names (db.<zone>) instead of hard-coded AWS endpoints.
# ---------------------------------------------------------------------------
resource "aws_route53_zone" "private" {
  name    = var.zone_name
  comment = "Private zone for ${var.name}"

  dynamic "vpc" {
    for_each = var.vpc_ids
    content {
      vpc_id = vpc.value
    }
  }

  tags = var.tags
}

resource "aws_route53_record" "cname" {
  for_each = var.cname_records

  zone_id = aws_route53_zone.private.zone_id
  name    = "${each.key}.${var.zone_name}"
  type    = "CNAME"
  ttl     = 60
  records = [each.value]
}

# ---------------------------------------------------------------------------
# Hybrid DNS over the VPN (optional)
#   inbound  : on-prem DNS servers forward <zone_name> queries into AWS
#   outbound : AWS workloads resolve the on-prem domain via on-prem DNS
# ---------------------------------------------------------------------------
resource "aws_security_group" "resolver" {
  count = var.enable_hybrid_dns ? 1 : 0

  name_prefix = "${var.name}-resolver-"
  description = "Route 53 Resolver endpoints"
  vpc_id      = var.resolver_vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-resolver-sg" })
}

resource "aws_vpc_security_group_ingress_rule" "resolver_dns" {
  for_each = var.enable_hybrid_dns ? {
    for pair in setproduct(var.on_prem_cidrs, ["tcp", "udp"]) : "${pair[0]}-${pair[1]}" => {
      cidr     = pair[0]
      protocol = pair[1]
    }
  } : {}

  security_group_id = aws_security_group.resolver[0].id
  description       = "DNS from on-prem"
  ip_protocol       = each.value.protocol
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = each.value.cidr
}

resource "aws_vpc_security_group_egress_rule" "resolver_dns" {
  for_each = var.enable_hybrid_dns ? {
    for pair in setproduct(var.on_prem_dns_servers, ["tcp", "udp"]) : "${pair[0]}-${pair[1]}" => {
      ip       = pair[0]
      protocol = pair[1]
    }
  } : {}

  security_group_id = aws_security_group.resolver[0].id
  description       = "DNS to on-prem resolvers"
  ip_protocol       = each.value.protocol
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = "${each.value.ip}/32"
}

resource "aws_route53_resolver_endpoint" "inbound" {
  count = var.enable_hybrid_dns ? 1 : 0

  name               = "${var.name}-inbound"
  direction          = "INBOUND"
  security_group_ids = [aws_security_group.resolver[0].id]

  dynamic "ip_address" {
    for_each = var.resolver_subnet_ids
    content {
      subnet_id = ip_address.value
    }
  }

  tags = var.tags
}

resource "aws_route53_resolver_endpoint" "outbound" {
  count = var.enable_hybrid_dns ? 1 : 0

  name               = "${var.name}-outbound"
  direction          = "OUTBOUND"
  security_group_ids = [aws_security_group.resolver[0].id]

  dynamic "ip_address" {
    for_each = var.resolver_subnet_ids
    content {
      subnet_id = ip_address.value
    }
  }

  tags = var.tags
}

resource "aws_route53_resolver_rule" "on_prem" {
  count = var.enable_hybrid_dns ? 1 : 0

  name                 = "${var.name}-forward-on-prem"
  domain_name          = var.on_prem_domain
  rule_type            = "FORWARD"
  resolver_endpoint_id = aws_route53_resolver_endpoint.outbound[0].id

  dynamic "target_ip" {
    for_each = var.on_prem_dns_servers
    content {
      ip = target_ip.value
    }
  }

  tags = var.tags
}

resource "aws_route53_resolver_rule_association" "on_prem" {
  count = var.enable_hybrid_dns ? 1 : 0

  resolver_rule_id = aws_route53_resolver_rule.on_prem[0].id
  vpc_id           = var.resolver_vpc_id
}
