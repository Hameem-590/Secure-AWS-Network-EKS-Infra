output "vpn_connection_id" {
  value = aws_vpn_connection.this.id
}

output "vpn_gateway_id" {
  value = aws_vpn_gateway.this.id
}

output "tunnel_outside_ips" {
  description = "AWS endpoints to configure on the on-prem device."
  value = [
    aws_vpn_connection.this.tunnel1_address,
    aws_vpn_connection.this.tunnel2_address,
  ]
}
