variable "name" {
  type = string
}

variable "zone_name" {
  description = "Private hosted zone name, e.g. platform.internal"
  type        = string
}

variable "vpc_ids" {
  description = "VPCs associated with the private zone."
  type        = list(string)
}

variable "cname_records" {
  description = "Short name => target. Creates <name>.<zone_name> CNAMEs."
  type        = map(string)
  default     = {}
}

variable "enable_hybrid_dns" {
  description = "Create Route 53 Resolver inbound/outbound endpoints for on-prem DNS integration."
  type        = bool
  default     = false
}

variable "resolver_vpc_id" {
  description = "VPC that hosts the resolver endpoints (the one with the VPN)."
  type        = string
  default     = null
}

variable "resolver_subnet_ids" {
  description = "Two or more private subnets for resolver endpoint ENIs."
  type        = list(string)
  default     = []
}

variable "on_prem_cidrs" {
  description = "On-prem networks allowed to query the inbound endpoint."
  type        = list(string)
  default     = []
}

variable "on_prem_domain" {
  description = "On-prem DNS domain forwarded by the outbound endpoint, e.g. corp.example.local"
  type        = string
  default     = null
}

variable "on_prem_dns_servers" {
  description = "On-prem DNS server IPs."
  type        = list(string)
  default     = []
}

variable "tags" {
  type    = map(string)
  default = {}
}
