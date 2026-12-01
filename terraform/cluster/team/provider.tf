terraform {
  required_version = ">= 1.5.7" # terraform-aws-modules/eks//v21 requires >= 1.5.7

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # terraform-aws-modules/vpc//v6 and /eks//v21 require aws >= 6.28/6.59
    }
  }
  # tls/time/null/cloudinit come in implicitly via terraform-aws-modules/eks.
}

provider "aws" {
  region = local.aws_region
}

# No kubernetes provider here — pure AWS, matching terraform/core-infra's
# own split. Anything needing a kubernetes/helm provider against this
# cluster lives in ../team-provisioner instead, which always runs after
# this module's script has refreshed the kubeconfig context — avoids the
# "cluster doesn't exist (or kubeconfig points at a stale one) yet" problem
# a combined apply would hit on every from-scratch deploy.
