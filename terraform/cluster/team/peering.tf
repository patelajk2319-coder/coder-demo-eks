# VPC peering back to the platform cluster (terraform/core-infra, this same
# repo) so the team provisioner can reach its NLB. Touches the platform's
# live route tables/SG (found by tag) — review before applying.

provider "aws" {
  alias  = "platform"
  region = local.platform_region
}

locals {
  platform_region = "eu-west-1" # terraform/core-infra's fixed region, see its locals.tf

  # terraform/core-infra's VPC module `name` — its route tables are tagged
  # "<name>-public"/"-private" by the terraform-aws-modules/vpc module.
  platform_vpc_name = "coder-demo-vpc"
}

data "terraform_remote_state" "platform" {
  backend = "local"
  config = {
    path = "${path.module}/../../core-infra/terraform.tfstate"
  }
}

data "aws_vpc" "platform" {
  provider = aws.platform
  id       = data.terraform_remote_state.platform.outputs.vpc_id
}

data "aws_route_table" "platform_public" {
  provider = aws.platform
  vpc_id   = data.aws_vpc.platform.id

  filter {
    name   = "tag:Name"
    values = ["${local.platform_vpc_name}-public"]
  }
}

data "aws_route_table" "platform_private" {
  provider = aws.platform
  vpc_id   = data.aws_vpc.platform.id

  filter {
    name   = "tag:Name"
    values = ["${local.platform_vpc_name}-private"]
  }
}

resource "aws_vpc_peering_connection" "to_platform" {
  vpc_id      = module.vpc.vpc_id
  peer_vpc_id = data.aws_vpc.platform.id
  peer_region = local.platform_region

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-to-platform"
  })
}

# Accepter lives in the platform's region/account — same account here, so
# auto_accept works without a manual approval step.
resource "aws_vpc_peering_connection_accepter" "platform" {
  provider                  = aws.platform
  vpc_peering_connection_id = aws_vpc_peering_connection.to_platform.id
  auto_accept               = true

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-to-platform-accepter"
  })
}

# ── Routes: this cluster's side ────────────────────────────────────────────────

resource "aws_route" "public_to_platform" {
  route_table_id            = module.vpc.public_route_table_ids[0]
  destination_cidr_block    = data.aws_vpc.platform.cidr_block
  vpc_peering_connection_id = aws_vpc_peering_connection.to_platform.id
}

resource "aws_route" "private_to_platform" {
  route_table_id            = module.vpc.private_route_table_ids[0]
  destination_cidr_block    = data.aws_vpc.platform.cidr_block
  vpc_peering_connection_id = aws_vpc_peering_connection.to_platform.id
}

# ── Routes: the platform's side — additive only, one route each ───────────────

resource "aws_route" "platform_public_to_team" {
  provider                  = aws.platform
  route_table_id            = data.aws_route_table.platform_public.id
  destination_cidr_block    = module.vpc.vpc_cidr_block
  vpc_peering_connection_id = aws_vpc_peering_connection.to_platform.id

  depends_on = [aws_vpc_peering_connection_accepter.platform]
}

resource "aws_route" "platform_private_to_team" {
  provider                  = aws.platform
  route_table_id            = data.aws_route_table.platform_private.id
  destination_cidr_block    = module.vpc.vpc_cidr_block
  vpc_peering_connection_id = aws_vpc_peering_connection.to_platform.id

  depends_on = [aws_vpc_peering_connection_accepter.platform]
}

# The NLB's own security-group ingress rule lives in
# terraform/cluster/team-provisioner instead, not here — the AWS Load
# Balancer Controller only creates that security group once terraform/coder
# deploys Coder's Service, which happens after this module (part of task
# infra, before task coder). Looking it up here would fail with "no matching
# EC2 Security Group found" on every fresh deploy.

# No private-zone association here, unlike the old standalone repo — this
# repo's CODER_ACCESS_URL is the NLB's own AWS-assigned hostname (see
# terraform/coder), which resolves via public DNS to a VPC-private address.
# Reachability is the security-group rule above plus the routes, not DNS.
