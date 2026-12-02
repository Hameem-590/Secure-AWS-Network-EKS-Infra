variable "identifier" {
  description = "RDS instance identifier."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  description = "Isolated database subnet IDs (at least two AZs)."
  type        = list(string)
}

variable "allowed_security_group_ids" {
  description = "Security groups allowed to connect on 5432, keyed by a label used in the rule description."
  type        = map(string)
  default     = {}
}

variable "allowed_cidr_blocks" {
  description = "CIDRs allowed to connect on 5432 (peer VPC, on-prem), keyed by label."
  type        = map(string)
  default     = {}
}

variable "engine_version" {
  description = "PostgreSQL version. A major version (\"17\") lets RDS pick the latest minor."
  type        = string
  default     = "17"
}

variable "instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "database_name" {
  type    = string
  default = "appdb"
}

variable "master_username" {
  type    = string
  default = "dbadmin"
}

variable "allocated_storage" {
  type    = number
  default = 20
}

variable "max_allocated_storage" {
  description = "Upper bound for storage autoscaling."
  type        = number
  default     = 100
}

variable "multi_az" {
  description = "Run a synchronous standby in a second AZ with automatic failover."
  type        = bool
  default     = true
}

variable "backup_retention_days" {
  type    = number
  default = 7
}

variable "deletion_protection" {
  type    = bool
  default = true
}

variable "skip_final_snapshot" {
  type    = bool
  default = false
}

variable "performance_insights_enabled" {
  description = "Query-level performance metrics (7-day retention is free)."
  type        = bool
  default     = true
}

variable "tags" {
  type    = map(string)
  default = {}
}
