locals {
  name_prefix = "coder-demo"
  # Fixed, not a variable — single-region demo stack; a real region change
  # would also mean revisiting AZ/subnet assumptions anyway.
  aws_region = "eu-west-1"

  # Fixed, not a variable — nothing in this repo ever overrides it.
  postgres_admin_username = "pgadmin"

  # Latest version EKS currently gives standard (not extended) support —
  # queried live, not hardcoded, so a fresh deploy never starts out-of-support.
  latest_standard_support_version = sort(
    [for v in data.aws_eks_cluster_versions.standard_support.cluster_versions : v.cluster_version]
  )[length(data.aws_eks_cluster_versions.standard_support.cluster_versions) - 1]

  kubernetes_version = coalesce(var.kubernetes_version, local.latest_standard_support_version)

  common_tags = merge(var.tags, {
    region = local.aws_region
  })
}

data "aws_eks_cluster_versions" "standard_support" {
  version_status = "STANDARD_SUPPORT"
}
