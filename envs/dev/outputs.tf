output "app_vpc_id" {
  value = module.app_vpc.vpc_id
}

output "shared_vpc_id" {
  value = module.shared_vpc.vpc_id
}

output "nat_public_ips" {
  description = "Egress IPs of the private tier (allow-list these on third-party APIs)."
  value       = module.app_vpc.nat_public_ips
}

output "peering_connection_id" {
  value = module.peering.peering_connection_id
}

output "eks_cluster_name" {
  value = module.eks.cluster_name
}

output "kubeconfig_command" {
  value = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

output "rds_endpoint" {
  value = module.rds.endpoint
}

output "rds_private_dns_name" {
  description = "Stable name apps should use instead of the raw RDS endpoint."
  value       = module.dns.record_fqdns["db"]
}

output "rds_master_secret_arn" {
  value = module.rds.master_user_secret_arn
}

output "vpn_tunnel_outside_ips" {
  value = var.enable_vpn ? module.vpn[0].tunnel_outside_ips : []
}

output "dns_inbound_resolver_ips" {
  value = module.dns.inbound_resolver_ips
}
