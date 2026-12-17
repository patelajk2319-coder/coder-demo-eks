# EC2 permissions for templates that provision real compute directly,
# not Kubernetes resources. Scoped to this cluster's VPC and to instances
# already tagged var.tags.project, so this role can't touch anything it didn't create.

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

  # Templates resolve their AMI via AWS's own SSM-published pointer, not a
  # name-filtered aws_ami lookup — scoped to that one parameter path.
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

  # ec2:Vpc doesn't work as a condition on CreateSecurityGroup (confirmed
  # empirically — never matches), so unconditional; RunInstances' own
  # ec2:Vpc check still confines real use to the team VPC.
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
