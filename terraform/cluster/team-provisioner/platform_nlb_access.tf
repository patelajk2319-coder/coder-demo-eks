# Allows the team cluster to reach the platform's NLB listener. Lives
# here, not ../team, since the ALB controller only creates this security
# group after terraform/coder deploys. Found by tag, not an output.
data "aws_security_group" "platform_nlb" {
  provider = aws.platform

  filter {
    name   = "tag:elbv2.k8s.aws/cluster"
    values = [data.terraform_remote_state.platform_core.outputs.cluster_name]
  }
  filter {
    name   = "tag:service.k8s.aws/resource"
    values = ["ManagedLBSecurityGroup"]
  }
}

resource "aws_vpc_security_group_ingress_rule" "platform_nlb_from_team" {
  provider          = aws.platform
  security_group_id = data.aws_security_group.platform_nlb.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = data.terraform_remote_state.team.outputs.vpc_cidr_block
  description       = "coder-team-demo-eks - external provisioner"
}
