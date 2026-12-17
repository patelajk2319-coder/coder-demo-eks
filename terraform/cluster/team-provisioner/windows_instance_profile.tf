# SSM Session Manager access for Windows workspace instances — no RDP/agent
# connection needed to inspect one, useful for any future diagnosis, not
# just coder-template-windows's current bootstrap debugging.

resource "aws_iam_role" "windows_workspace_instance" {
  name = "${data.terraform_remote_state.team.outputs.cluster_name}-windows-workspace"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "windows_workspace_instance_ssm" {
  role       = aws_iam_role.windows_workspace_instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "windows_workspace_instance" {
  name = "${data.terraform_remote_state.team.outputs.cluster_name}-windows-workspace"
  role = aws_iam_role.windows_workspace_instance.name
}

# The provisioner's own role must be allowed to attach this specific role to
# an instance at launch (RunInstances with IamInstanceProfile) — scoped to
# just this one role, not iam:PassRole on "*".
data "aws_iam_policy_document" "provisioner_pass_role" {
  statement {
    sid       = "PassWindowsWorkspaceInstanceRole"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.windows_workspace_instance.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "provisioner_pass_role" {
  name   = "${data.terraform_remote_state.team.outputs.cluster_name}-provisioner-pass-role"
  policy = data.aws_iam_policy_document.provisioner_pass_role.json
  tags   = var.tags
}

resource "aws_iam_role_policy_attachment" "provisioner_pass_role" {
  role       = module.provisioner_ec2_irsa.name
  policy_arn = aws_iam_policy.provisioner_pass_role.arn
}
