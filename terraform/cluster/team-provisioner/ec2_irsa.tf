# EC2 permissions for the provisioner daemon — needed for templates that
# provision real compute directly (coder-template-windows) rather than
# Kubernetes resources. Scoped to this cluster's own VPC and tag, not the
# whole account: RunInstances' networking (subnet/security-group) requires
# ec2:Vpc = this VPC, and the stop/start/terminate lifecycle requires the
# instance already carry var.tags.project — set unconditionally by every
# template's aws_instance, so this role can't touch anything it didn't
# create.

data "aws_caller_identity" "current" {}

locals {
  team_vpc_arn = "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:vpc/${data.terraform_remote_state.team.outputs.vpc_id}"
}

data "aws_iam_policy_document" "provisioner_ec2" {
  # Describe* calls don't support resource-level scoping — AWS requires "*".
  statement {
    sid    = "DescribeReadOnly"
    effect = "Allow"
    actions = [
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceStatus",
      "ec2:DescribeInstanceAttribute",
      "ec2:DescribeInstanceCreditSpecifications",
      "ec2:DescribeInstanceTypes",
      "ec2:DescribeImages",
      "ec2:DescribeSubnets",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeVolumes",
      "ec2:DescribeTags",
      "ec2:DescribeNetworkInterfaces",
    ]
    resources = ["*"]
  }

  # coder-template-windows resolves its AMI via AWS's own SSM-published
  # pointer, not a name-filtered aws_ami lookup. Scoped to that one
  # parameter path, not every SSM parameter in the account.
  statement {
    sid     = "ReadWindowsAmiSsmParameter"
    effect  = "Allow"
    actions = ["ssm:GetParameter"]
    resources = [
      "arn:aws:ssm:${local.aws_region}::parameter/aws/service/ami-windows-latest/*",
    ]
  }

  # RunInstances touches several resource types in one call; AWS requires
  # permission on each. Instance/volume/network-interface/key-pair can't be
  # scoped further (they don't exist until the call succeeds).
  statement {
    sid     = "RunInstancesCompute"
    effect  = "Allow"
    actions = ["ec2:RunInstances"]
    resources = [
      "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:instance/*",
      "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:volume/*",
      "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:network-interface/*",
      "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:key-pair/*",
    ]
  }

  # Subnet/security-group: restricted to this cluster's VPC specifically.
  statement {
    sid     = "RunInstancesNetworkScopedToTeamVpc"
    effect  = "Allow"
    actions = ["ec2:RunInstances"]
    resources = [
      "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:subnet/*",
      "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:security-group/*",
    ]
    condition {
      test     = "StringEquals"
      variable = "ec2:Vpc"
      values   = [local.team_vpc_arn]
    }
  }

  # AMI: restricted to Amazon-owned images only — no arbitrary/third-party AMIs.
  statement {
    sid       = "RunInstancesAmazonAmisOnly"
    effect    = "Allow"
    actions   = ["ec2:RunInstances"]
    resources = ["arn:aws:ec2:${local.aws_region}::image/*"]
    condition {
      test     = "StringEquals"
      variable = "ec2:Owner"
      values   = ["amazon"]
    }
  }

  # Each workspace template (coder-template-windows) manages its own security
  # group as a separate Terraform resource — distinct from RunInstances just
  # using one that already exists, above. AWS checks CreateSecurityGroup
  # against the vpc resource it's created in AND the new security-group
  # resource itself (confirmed from the actual API error, which names the
  # vpc ARN specifically) — but ec2:Vpc doesn't work as a condition on either
  # for this action (confirmed empirically via simulate-custom-policy: the
  # same condition that correctly scopes RunInstances' reference to an
  # *existing* subnet/security-group just never matches here at all, not
  # even evaluating false). No VPC-level scoping at create time, then — but
  # real use is still confined to the team VPC regardless, via RunInstances'
  # own working ec2:Vpc statement: a security group created outside it can
  # never be attached to an instance this role can launch. Tagging only at
  # creation time; rule changes and deletion scoped to this project's own
  # tag, so it can't touch a security group it didn't create.
  statement {
    sid     = "CreateSecurityGroup"
    effect  = "Allow"
    actions = ["ec2:CreateSecurityGroup"]
    resources = [
      "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:vpc/*",
      "arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:security-group/*",
    ]
  }

  statement {
    sid       = "TagSecurityGroupOnCreateOnly"
    effect    = "Allow"
    actions   = ["ec2:CreateTags"]
    resources = ["arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:security-group/*"]
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["CreateSecurityGroup"]
    }
  }

  statement {
    sid    = "SecurityGroupRulesAndDeleteScopedToOwnWorkspaces"
    effect = "Allow"
    actions = [
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:DeleteSecurityGroup",
    ]
    resources = ["arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:security-group/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/project"
      values   = [var.tags["project"]]
    }
  }

  # Auto-tagging at launch only — not a general tagging grant.
  statement {
    sid       = "TagOnLaunchOnly"
    effect    = "Allow"
    actions   = ["ec2:CreateTags"]
    resources = ["arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["RunInstances"]
    }
  }

  # Stop/start/terminate: only instances already tagged as this project's —
  # i.e. ones a Coder template here created, never an unrelated instance.
  statement {
    sid    = "LifecycleScopedToOwnWorkspaces"
    effect = "Allow"
    actions = [
      "ec2:StopInstances",
      "ec2:StartInstances",
      "ec2:TerminateInstances",
      "ec2:RebootInstances",
    ]
    resources = ["arn:aws:ec2:${local.aws_region}:${data.aws_caller_identity.current.account_id}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/project"
      values   = [var.tags["project"]]
    }
  }
}

resource "aws_iam_policy" "provisioner_ec2" {
  name   = "${data.terraform_remote_state.team.outputs.cluster_name}-provisioner-ec2"
  policy = data.aws_iam_policy_document.provisioner_ec2.json
  tags   = var.tags
}

module "provisioner_ec2_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts"
  version = "~> 6.0"

  name = "${data.terraform_remote_state.team.outputs.cluster_name}-provisioner-ec2"

  oidc_providers = {
    main = {
      provider_arn               = data.terraform_remote_state.team.outputs.oidc_provider_arn
      namespace_service_accounts = ["${kubernetes_namespace.coder_provisioner.metadata[0].name}:coder-provisioner"]
    }
  }

  policies = {
    ec2_workspaces = aws_iam_policy.provisioner_ec2.arn
  }

  tags = var.tags
}
