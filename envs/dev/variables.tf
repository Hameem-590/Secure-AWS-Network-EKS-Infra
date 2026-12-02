# --- General ---------------------------------------------------------------
variable "project" {
  type    = string
  default = "secure-platform"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "azs" {
  type    = list(string)
  default = ["ap-south-1a", "ap-south-1b"]
}

# --- Networking ------------------------------------------------------------
variable "app_vpc_cidr" {
  type    = string
  default = "10.10.0.0/16"
}

variable "shared_vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "single_nat_gateway" {
  description = "One NAT for the whole VPC (cheap, dev) vs one per AZ (HA, prod)."
  type        = bool
  default     = true
}

# --- Hybrid connectivity ---------------------------------------------------
variable "enable_vpn" {
  description = "Create the Site-to-Site VPN (about $0.05/hour while it exists)."
  type        = bool
  default     = false
}

variable "customer_gateway_ip" {
  description = "Public IP of the on-prem VPN device."
  type        = string
  default     = "203.0.113.10" # RFC 5737 documentation address; replace before enabling the VPN
}

variable "on_prem_cidrs" {
  type    = list(string)
  default = ["192.168.0.0/16"]
}

variable "on_prem_summary_cidr" {
  type    = string
  default = "192.168.0.0/16"
}

variable "enable_hybrid_dns" {
  description = "Route 53 Resolver endpoints for two-way DNS with on-prem (requires enable_vpn)."
  type        = bool
  default     = false
}

variable "on_prem_domain" {
  type    = string
  default = "corp.example.local"
}

variable "on_prem_dns_servers" {
  type    = list(string)
  default = ["192.168.1.10", "192.168.1.11"]
}

variable "private_zone_name" {
  type    = string
  default = "platform.internal"
}

# --- EKS -------------------------------------------------------------------
variable "kubernetes_version" {
  type    = string
  default = "1.35"
}

variable "eks_api_allowed_cidrs" {
  description = "Your public IP(s) as /32 for kubectl. Empty list = private API endpoint only."
  type        = list(string)
  default     = []
}

variable "eks_admin_principal_arns" {
  description = "Extra IAM principals that get cluster-admin (the creator gets it automatically)."
  type        = list(string)
  default     = []
}

variable "node_instance_types" {
  type    = list(string)
  default = ["t3.medium"]
}

variable "node_capacity_type" {
  type    = string
  default = "ON_DEMAND"
}

variable "node_min_size" {
  type    = number
  default = 2
}

variable "node_desired_size" {
  type    = number
  default = 2
}

variable "node_max_size" {
  type    = number
  default = 4
}

# --- RDS -------------------------------------------------------------------
variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "db_multi_az" {
  type    = bool
  default = true
}

variable "db_deletion_protection" {
  description = "Keep on outside of throwaway labs. When false, the final snapshot is skipped too."
  type        = bool
  default     = false
}
