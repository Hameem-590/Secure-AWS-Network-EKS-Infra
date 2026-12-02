variable "name" {
  description = "Name prefix for every resource in this VPC."
  type        = string
}

variable "region" {
  description = "AWS region (used for the S3 gateway endpoint service name)."
  type        = string
}

variable "cidr_block" {
  description = "VPC CIDR. A /16 is expected so the subnet math has room for three tiers."
  type        = string

  validation {
    condition     = can(cidrhost(var.cidr_block, 0)) && tonumber(split("/", var.cidr_block)[1]) == 16
    error_message = "cidr_block must be a valid /16."
  }
}

variable "azs" {
  description = "Availability zones to spread subnets across (2 or 3)."
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2 && length(var.azs) <= 3
    error_message = "Use 2 or 3 AZs."
  }
}

variable "create_public_subnets" {
  description = "Create the public tier (IGW, public subnets, NAT). Disable for an internal-only VPC."
  type        = bool
  default     = true
}

variable "create_database_subnets" {
  description = "Create the isolated database tier."
  type        = bool
  default     = true
}

variable "enable_nat_gateway" {
  description = "Give private subnets outbound internet access through NAT."
  type        = bool
  default     = true
}

variable "single_nat_gateway" {
  description = "Use one shared NAT gateway (cheaper) instead of one per AZ (highly available)."
  type        = bool
  default     = false
}

variable "trusted_cidrs" {
  description = "Extra networks (peer VPCs, on-prem) allowed into the private tier by the NACL."
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.trusted_cidrs) <= 8
    error_message = "At most 8 trusted CIDRs (NACL rule-number space)."
  }
}

variable "database_trusted_cidrs" {
  description = "Extra networks allowed to reach PostgreSQL in the database tier (e.g. on-prem over VPN)."
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.database_trusted_cidrs) <= 8
    error_message = "At most 8 database trusted CIDRs."
  }
}

variable "public_subnet_tags" {
  description = "Extra tags for public subnets (e.g. kubernetes.io/role/elb)."
  type        = map(string)
  default     = {}
}

variable "private_subnet_tags" {
  description = "Extra tags for private subnets (e.g. kubernetes.io/role/internal-elb)."
  type        = map(string)
  default     = {}
}

variable "enable_flow_logs" {
  description = "Ship VPC Flow Logs to CloudWatch."
  type        = bool
  default     = true
}

variable "flow_log_retention_days" {
  description = "CloudWatch retention for flow logs."
  type        = number
  default     = 30
}

variable "flow_log_kms_key_arn" {
  description = "Optional KMS key to encrypt the flow-log group."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
