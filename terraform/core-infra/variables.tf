variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for the public subnets (NAT gateway / IGW egress only — no workloads scheduled here)"
  type        = list(string)
  default     = ["10.0.0.0/24", "10.0.1.0/24"]
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for the private EKS node subnets"
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}

variable "database_subnet_cidrs" {
  description = "CIDR blocks for the isolated RDS subnets (no route to the internet)"
  type        = list(string)
  default     = ["10.0.20.0/24", "10.0.21.0/24"]
}

variable "kubernetes_version" {
  description = "Kubernetes version for the EKS cluster. Null (the default) resolves to the latest version currently in EKS standard support at apply time — see locals.tf. Safe for a from-scratch cluster; pin explicitly instead if ever re-applying in place against an existing cluster, since EKS rejects skipping minor versions."
  type        = string
  default     = null
}

variable "node_instance_type" {
  description = "EC2 instance type for the coderd node pool"
  type        = string
  default     = "m6i.xlarge"
}

variable "node_desired_count" {
  description = "Desired node count for the coderd node pool"
  type        = number
  default     = 2
}

variable "node_min_count" {
  description = "Minimum node count for the coderd node pool's autoscaler"
  type        = number
  default     = 1
}

variable "node_max_count" {
  description = "Maximum node count for the coderd node pool's autoscaler"
  type        = number
  default     = 3
}

variable "system_node_instance_type" {
  description = "EC2 instance type for the system node pool (ALB controller, CSI drivers, CoreDNS) — smaller than coderd's, since these are lightweight controllers"
  type        = string
  default     = "m6i.large"
}

variable "log_retention_days" {
  description = "Number of days to retain CloudWatch logs"
  type        = number
  default     = 30
}

variable "postgres_admin_password" {
  description = "RDS PostgreSQL administrator password"
  type        = string
  sensitive   = true
}

variable "postgres_engine_version" {
  description = "PostgreSQL major engine version"
  type        = string
  default     = "16"
}

variable "postgres_instance_class" {
  description = "Instance class for the RDS PostgreSQL instance"
  type        = string
  default     = "db.t3.medium"
}

variable "postgres_storage_gb" {
  description = "Allocated storage in GB for the RDS instance"
  type        = number
  default     = 32
}

variable "github_oauth_client_secret" {
  description = "GitHub OAuth App client secret — stored in Secrets Manager for Coder's external auth integration"
  type        = string
  sensitive   = true
}

variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default = {
    project     = "coder-demo"
    managed-by  = "terraform"
    environment = "demo"
  }
}
