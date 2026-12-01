terraform {
  required_version = ">= 1.5.7"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # matches ../team — the IAM submodule needs >= 6.28
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.30"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.14"
    }
  }
}

provider "aws" {
  region = local.aws_region
}

# The platform's region — needed for the NLB security-group rule in
# platform_nlb_access.tf.
provider "aws" {
  alias  = "platform"
  region = "eu-west-1" # terraform/core-infra's fixed region, see its locals.tf
}

# Uses the kubeconfig written by scripts/11_deploy_team_cluster.sh
# (aws eks update-kubeconfig --alias <cluster>-admin) once the cluster exists.
provider "kubernetes" {
  config_path    = "~/.kube/config"
  config_context = "${data.terraform_remote_state.team.outputs.cluster_name}-admin"
}

provider "helm" {
  kubernetes {
    config_path    = "~/.kube/config"
    config_context = "${data.terraform_remote_state.team.outputs.cluster_name}-admin"
  }
}

locals {
  # Fixed, not a variable — see ../team/locals.tf.
  aws_region = "eu-west-2"
}

# Reads the team cluster's own state.
data "terraform_remote_state" "team" {
  backend = "local"
  config = {
    path = "${path.module}/../team/terraform.tfstate"
  }
}

# Reads the platform's coderd state for the provisioner key it mints
# (coderd_provisioner_key.team_demo) — no more manual copy-paste between
# repos, see terraform/coderd/outputs.tf.
data "terraform_remote_state" "coderd" {
  backend = "local"
  config = {
    path = "${path.module}/../../coderd/terraform.tfstate"
  }
}

# Reads the platform's Coder state for its access URL (the internal NLB
# hostname) — see terraform/coder/outputs.tf.
data "terraform_remote_state" "coder" {
  backend = "local"
  config = {
    path = "${path.module}/../../coder/terraform.tfstate"
  }
}

# Reads the platform's core-infra state for its EKS cluster name — needed to
# find the NLB's security group by tag in platform_nlb_access.tf.
data "terraform_remote_state" "platform_core" {
  backend = "local"
  config = {
    path = "${path.module}/../../core-infra/terraform.tfstate"
  }
}
