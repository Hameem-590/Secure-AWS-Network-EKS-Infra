variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr" {
  description = "AWS-side network advertised over the tunnels."
  type        = string
}

variable "route_table_ids" {
  description = "VPC route tables that should learn on-prem routes from the VGW."
  type        = list(string)
}

variable "customer_gateway_ip" {
  description = "Public IP of the on-prem VPN device."
  type        = string

  validation {
    condition     = can(cidrhost("${var.customer_gateway_ip}/32", 0))
    error_message = "customer_gateway_ip must be an IPv4 address."
  }
}

variable "customer_bgp_asn" {
  description = "On-prem BGP ASN (still required for static VPNs)."
  type        = number
  default     = 65000
}

variable "amazon_side_asn" {
  description = "ASN for the Virtual Private Gateway."
  type        = number
  default     = 64512
}

variable "static_routes_only" {
  description = "Use static routes (true) or BGP (false)."
  type        = bool
  default     = true
}

variable "on_prem_cidrs" {
  description = "On-prem networks reachable through the tunnels."
  type        = list(string)
}

variable "on_prem_summary_cidr" {
  description = "Summary of the on-prem side used as the tunnel traffic selector."
  type        = string
}

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "alarm_sns_topic_arns" {
  description = "SNS topics notified when a tunnel goes down."
  type        = list(string)
  default     = []
}

variable "tags" {
  type    = map(string)
  default = {}
}
