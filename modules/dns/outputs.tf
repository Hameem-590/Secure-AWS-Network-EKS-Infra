output "zone_id" {
  value = aws_route53_zone.private.zone_id
}

output "zone_name" {
  value = aws_route53_zone.private.name
}

output "record_fqdns" {
  value = { for k, r in aws_route53_record.cname : k => r.fqdn }
}

output "inbound_resolver_ips" {
  description = "Point on-prem conditional forwarders for the private zone at these IPs."
  value       = var.enable_hybrid_dns ? [for ip in aws_route53_resolver_endpoint.inbound[0].ip_address : ip.ip] : []
}
