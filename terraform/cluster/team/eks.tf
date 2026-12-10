# Registry module, not hand-rolled.

# The module sets bootstrap_self_managed_addons = false, unlike a plain
# aws_eks_cluster — vpc-cni/kube-proxy need before_compute to bootstrap nodes.
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = "${local.name_prefix}-eks"
  kubernetes_version = local.kubernetes_version

  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets
  control_plane_subnet_ids = concat(module.vpc.public_subnets, module.vpc.private_subnets)

  endpoint_public_access  = true
  endpoint_private_access = true

  # Modern IAM-native cluster access (replaces the legacy aws-auth ConfigMap).
  authentication_mode = "API"

  # Grants the deployer cluster-admin — resolves the real IAM role ARN for
  # SSO/assumed-role callers internally (aws_iam_session_context).
  enable_cluster_creator_admin_permissions = true

  enabled_log_types = ["api", "audit", "authenticator"]

  create_cloudwatch_log_group            = true
  cloudwatch_log_group_retention_in_days = var.log_retention_days

  enable_irsa = true

  addons = {
    vpc-cni = {
      before_compute = true
      # Off by default — confirmed live, every NetworkPolicy on this
      # cluster (including the per-workspace ones predating this) was
      # silently unenforced without this. Needs vpc-cni >= v1.14.0.
      configuration_values = jsonencode({
        enableNetworkPolicy = "true"
      })
    }
    kube-proxy = {
      before_compute = true
    }
    # Every pool is tainted — no untainted fallback for CoreDNS to land on.
    coredns = {
      configuration_values = jsonencode({
        nodeSelector = { "coder.com/node-pool" = "system" }
        tolerations = [
          { key = "CriticalAddonsOnly", operator = "Exists" },
          { key = "node-role.kubernetes.io/control-plane", effect = "NoSchedule" },
          { key = "coder.com/node-pool", operator = "Equal", value = "system", effect = "NoSchedule" },
        ]
      })
    }
  }

  # Dedicated node pools, labeled + tainted — see README's Node Pools section.
  eks_managed_node_groups = {
    system = {
      instance_types = [var.node_instance_type]

      min_size     = var.node_min_count
      max_size     = var.node_max_count
      desired_size = var.node_desired_count

      labels = {
        "coder.com/node-pool" = "system"
      }
      taints = {
        dedicated = {
          key    = "coder.com/node-pool"
          value  = "system"
          effect = "NO_SCHEDULE"
        }
      }
    }

    provisioner = {
      instance_types = [var.provisioner_node_instance_type]

      min_size     = var.provisioner_node_min_count
      max_size     = var.provisioner_node_max_count
      desired_size = var.provisioner_node_desired_count

      labels = {
        "coder.com/node-pool" = "provisioner"
      }
      taints = {
        dedicated = {
          key    = "coder.com/node-pool"
          value  = "provisioner"
          effect = "NO_SCHEDULE"
        }
      }
    }

    workspaces = {
      instance_types = [var.workspace_node_instance_type]

      min_size     = var.workspace_node_min_count
      max_size     = var.workspace_node_max_count
      desired_size = var.workspace_node_desired_count

      labels = {
        "coder.com/node-pool" = "workspaces"
      }
      taints = {
        dedicated = {
          key    = "coder.com/node-pool"
          value  = "workspaces"
          effect = "NO_SCHEDULE"
        }
      }

      # AL2023 (our default ami_type) takes extra nodeadm user-data as
      # cloudinit_pre_nodeadm, not pre_bootstrap_user_data — that variable
      # only applies to AL2/Bottlerocket/Windows. The NodeConfig part is
      # merged into nodeadm's own containerd config, not patched after, so
      # there's no ordering race with nodeadm's own bootstrap.
      cloudinit_pre_nodeadm = [
        {
          content_type = "application/node.eks.aws"
          content      = <<-EOT
            ---
            apiVersion: node.eks.aws/v1alpha1
            kind: NodeConfig
            spec:
              containerd:
                config: |
                  [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.runsc]
                    runtime_type = 'io.containerd.runsc.v1'
          EOT
        },
        {
          content_type = "text/x-shellscript; charset=\"us-ascii\""
          content      = <<-EOT
            #!/bin/bash
            set -euxo pipefail
            GVISOR_RELEASE="20261207.3"
            ARCH=$(uname -m)
            URL="https://storage.googleapis.com/gvisor/releases/release/$${GVISOR_RELEASE}/$${ARCH}"
            cd /tmp
            curl -fsSLO "$${URL}/gvisor.tar.bz2"
            curl -fsSLO "$${URL}/gvisor.tar.bz2.sha512"
            sha512sum -c gvisor.tar.bz2.sha512
            tar -xjf gvisor.tar.bz2 -C /usr/local/bin
            rm -f gvisor.tar.bz2 gvisor.tar.bz2.sha512
          EOT
        }
      ]
    }
  }

  tags = local.common_tags
}
