# AWS Site-to-Site VPN: Virtual Private Gateway on the VPC side, Customer
# Gateway representing the on-prem router, two IPsec tunnels for redundancy.

resource "aws_vpn_gateway" "this" {
  vpc_id          = var.vpc_id
  amazon_side_asn = var.amazon_side_asn
  tags            = merge(var.tags, { Name = "${var.name}-vgw" })
}

resource "aws_customer_gateway" "this" {
  bgp_asn    = var.customer_bgp_asn
  ip_address = var.customer_gateway_ip
  type       = "ipsec.1"
  tags       = merge(var.tags, { Name = "${var.name}-cgw" })
}

resource "aws_cloudwatch_log_group" "tunnels" {
  name              = "/vpn/${var.name}/tunnels"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

resource "aws_vpn_connection" "this" {
  vpn_gateway_id      = aws_vpn_gateway.this.id
  customer_gateway_id = aws_customer_gateway.this.id
  type                = "ipsec.1"
  static_routes_only  = var.static_routes_only

  local_ipv4_network_cidr  = var.on_prem_summary_cidr
  remote_ipv4_network_cidr = var.vpc_cidr

  # Tunnel 1: modern crypto only (IKEv2, AES-256, SHA-256+, DH 14+)
  tunnel1_ike_versions                 = ["ikev2"]
  tunnel1_phase1_encryption_algorithms = ["AES256", "AES256-GCM-16"]
  tunnel1_phase2_encryption_algorithms = ["AES256", "AES256-GCM-16"]
  tunnel1_phase1_integrity_algorithms  = ["SHA2-256", "SHA2-384", "SHA2-512"]
  tunnel1_phase2_integrity_algorithms  = ["SHA2-256", "SHA2-384", "SHA2-512"]
  tunnel1_phase1_dh_group_numbers      = [14, 19, 20, 21]
  tunnel1_phase2_dh_group_numbers      = [14, 19, 20, 21]
  tunnel1_dpd_timeout_action           = "restart"

  tunnel1_log_options {
    cloudwatch_log_options {
      log_enabled       = true
      log_group_arn     = aws_cloudwatch_log_group.tunnels.arn
      log_output_format = "json"
    }
  }

  # Tunnel 2: same policy
  tunnel2_ike_versions                 = ["ikev2"]
  tunnel2_phase1_encryption_algorithms = ["AES256", "AES256-GCM-16"]
  tunnel2_phase2_encryption_algorithms = ["AES256", "AES256-GCM-16"]
  tunnel2_phase1_integrity_algorithms  = ["SHA2-256", "SHA2-384", "SHA2-512"]
  tunnel2_phase2_integrity_algorithms  = ["SHA2-256", "SHA2-384", "SHA2-512"]
  tunnel2_phase1_dh_group_numbers      = [14, 19, 20, 21]
  tunnel2_phase2_dh_group_numbers      = [14, 19, 20, 21]
  tunnel2_dpd_timeout_action           = "restart"

  tunnel2_log_options {
    cloudwatch_log_options {
      log_enabled       = true
      log_group_arn     = aws_cloudwatch_log_group.tunnels.arn
      log_output_format = "json"
    }
  }

  tags = merge(var.tags, { Name = "${var.name}-vpn" })
}

resource "aws_vpn_connection_route" "on_prem" {
  for_each = var.static_routes_only ? toset(var.on_prem_cidrs) : toset([])

  vpn_connection_id      = aws_vpn_connection.this.id
  destination_cidr_block = each.value
}

# Propagate on-prem routes into the selected VPC route tables so traffic to
# on-prem automatically goes through the VGW.
resource "aws_vpn_gateway_route_propagation" "this" {
  count = length(var.route_table_ids)

  vpn_gateway_id = aws_vpn_gateway.this.id
  route_table_id = var.route_table_ids[count.index]
}

# Alarm when a tunnel goes down (TunnelState drops below 1).
resource "aws_cloudwatch_metric_alarm" "tunnel_down" {
  alarm_name          = "${var.name}-vpn-tunnel-down"
  alarm_description   = "At least one Site-to-Site VPN tunnel is down."
  namespace           = "AWS/VPN"
  metric_name         = "TunnelState"
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = 2
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = var.alarm_sns_topic_arns

  dimensions = {
    VpnId = aws_vpn_connection.this.id
  }

  tags = var.tags
}
