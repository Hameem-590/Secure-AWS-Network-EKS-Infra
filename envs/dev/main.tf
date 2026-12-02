# Common tags (Project / Environment / ManagedBy) are applied to every
# resource through the provider's default_tags in providers.tf.
locals {
  name         = "${var.project}-${var.environment}"
  cluster_name = "${local.name}-eks"
}

# ===========================================================================
# 1. Networks
#    app VPC     : public / private / database tiers, runs EKS + RDS
#    shared VPC  : private-only "shared services" VPC (tooling, monitoring),
#                  reaches the app VPC over peering, has no internet path
# ===========================================================================
module "app_vpc" {
  source = "../../modules/network"

  name       = "${local.name}-app"
  region     = var.region
  cidr_block = var.app_vpc_cidr
  azs        = var.azs

  single_nat_gateway = var.single_nat_gateway

  # Peer VPC and on-prem are trusted by the private and database NACLs.
  trusted_cidrs          = concat([var.shared_vpc_cidr], var.enable_vpn ? var.on_prem_cidrs : [])
  database_trusted_cidrs = concat([var.shared_vpc_cidr], var.enable_vpn ? var.on_prem_cidrs : [])

  public_subnet_tags = {
    "kubernetes.io/role/elb"                      = "1"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb"             = "1"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
  }
}

module "shared_vpc" {
  source = "../../modules/network"

  name       = "${local.name}-shared"
  region     = var.region
  cidr_block = var.shared_vpc_cidr
  azs        = var.azs

  create_public_subnets   = false
  create_database_subnets = false
  enable_nat_gateway      = false

  trusted_cidrs = [var.app_vpc_cidr]
}

# ===========================================================================
# 2. VPC peering: app <-> shared
#    Routes are added to the app private + database tiers only; the public
#    tier never learns the shared VPC's CIDR.
# ===========================================================================
module "peering" {
  source = "../../modules/vpc-peering"

  name = "${local.name}-app-to-shared"

  requester_vpc_id = module.app_vpc.vpc_id
  requester_cidr   = module.app_vpc.vpc_cidr
  requester_route_table_ids = concat(
    module.app_vpc.private_route_table_ids,
    module.app_vpc.database_route_table_ids,
  )

  accepter_vpc_id          = module.shared_vpc.vpc_id
  accepter_cidr            = module.shared_vpc.vpc_cidr
  accepter_route_table_ids = module.shared_vpc.private_route_table_ids
}

# ===========================================================================
# 3. Site-to-Site VPN: on-prem <-> app VPC (optional, billed hourly)
# ===========================================================================
module "vpn" {
  source = "../../modules/site-to-site-vpn"
  count  = var.enable_vpn ? 1 : 0

  name     = local.name
  vpc_id   = module.app_vpc.vpc_id
  vpc_cidr = module.app_vpc.vpc_cidr

  route_table_ids = concat(
    module.app_vpc.private_route_table_ids,
    module.app_vpc.database_route_table_ids,
  )

  customer_gateway_ip  = var.customer_gateway_ip
  on_prem_cidrs        = var.on_prem_cidrs
  on_prem_summary_cidr = var.on_prem_summary_cidr
}

# ===========================================================================
# 4. EKS
# ===========================================================================
module "eks" {
  source = "../../modules/eks"

  cluster_name       = local.cluster_name
  kubernetes_version = var.kubernetes_version
  subnet_ids         = module.app_vpc.private_subnet_ids

  endpoint_public_access       = length(var.eks_api_allowed_cidrs) > 0
  endpoint_public_access_cidrs = var.eks_api_allowed_cidrs
  admin_principal_arns         = var.eks_admin_principal_arns

  node_groups = {
    general = {
      instance_types = var.node_instance_types
      capacity_type  = var.node_capacity_type
      min_size       = var.node_min_size
      desired_size   = var.node_desired_size
      max_size       = var.node_max_size
    }
  }
}

# ===========================================================================
# 5. RDS for PostgreSQL in the isolated database tier
# ===========================================================================
module "rds" {
  source = "../../modules/rds-postgres"

  identifier = "${local.name}-postgres"
  vpc_id     = module.app_vpc.vpc_id
  subnet_ids = module.app_vpc.database_subnet_ids

  allowed_security_group_ids = {
    eks-nodes = module.eks.cluster_security_group_id
  }

  allowed_cidr_blocks = merge(
    { shared-vpc = var.shared_vpc_cidr },
    var.enable_vpn ? { for i, c in var.on_prem_cidrs : "on-prem-${i}" => c } : {},
  )

  instance_class      = var.db_instance_class
  multi_az            = var.db_multi_az
  deletion_protection = var.db_deletion_protection
  skip_final_snapshot = !var.db_deletion_protection
}

# ===========================================================================
# 6. Route 53 private DNS (+ hybrid resolver endpoints when VPN is on)
# ===========================================================================
module "dns" {
  source = "../../modules/dns"

  name      = local.name
  zone_name = var.private_zone_name
  vpc_ids   = [module.app_vpc.vpc_id, module.shared_vpc.vpc_id]

  cname_records = {
    db = module.rds.address
  }

  enable_hybrid_dns   = var.enable_vpn && var.enable_hybrid_dns
  resolver_vpc_id     = module.app_vpc.vpc_id
  resolver_subnet_ids = slice(module.app_vpc.private_subnet_ids, 0, 2)
  on_prem_cidrs       = var.on_prem_cidrs
  on_prem_domain      = var.on_prem_domain
  on_prem_dns_servers = var.on_prem_dns_servers
}
