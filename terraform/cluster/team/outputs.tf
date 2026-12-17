output "cluster_name" {
  description = "Name of this EKS cluster"
  value       = module.eks.cluster_name
}

output "oidc_provider_arn" {
  description = "ARN of the IAM OIDC provider — used for IRSA role trust policies"
  value       = module.eks.oidc_provider_arn
}

output "vpc_cidr_block" {
  description = "This cluster's VPC CIDR — used by terraform/cluster/team-provisioner's platform-side security group rule"
  value       = module.vpc.vpc_cidr_block
}

output "vpc_id" {
  description = "This cluster's VPC ID — scopes the EC2 IAM policy (team-provisioner) to this VPC, not the whole account"
  value       = module.vpc.vpc_id
}

output "private_subnets" {
  description = "Private subnet IDs in this VPC — for workspace templates that provision EC2 instances directly"
  value       = module.vpc.private_subnets
}
