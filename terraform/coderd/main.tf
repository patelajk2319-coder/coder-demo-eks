data "coderd_organization" "default" {
  is_default = true
}

# Optional — skipped if licence.lic isn't present. create_before_destroy so a
# rotation doesn't briefly disable licensed features.
resource "coderd_license" "this" {
  count   = fileexists(var.licence_path) ? 1 : 0
  license = file(var.licence_path)

  lifecycle {
    create_before_destroy = true
  }
}

# Concrete resource, not for_each — only one external provisioner exists
# today. Add another when a second team is onboarded.
#
# depends_on because this needs the Premium license active and nothing here
# references it — without it, Terraform fires this in parallel with
# coderd_license and can lose the race on a from-scratch apply.
resource "coderd_provisioner_key" "team_demo" {
  name            = "team-demo"
  organization_id = data.coderd_organization.default.id
  tags = {
    team = "demo"
  }

  depends_on = [coderd_license.this]
}

# AI Gateway providers are database-stored, not env/YAML — this is the only
# way to register one. Name must stay "anthropic", matching the route path
# templates already point ANTHROPIC_BASE_URL at. No access_key_wo — auths
# via the coderd pod's own IRSA role, same as the rest of this stack.
#
# depends_on: needs the Premium license active, same race as the
# provisioner key above.
resource "coderd_ai_provider" "anthropic" {
  type         = "bedrock"
  name         = "anthropic"
  display_name = "AWS Bedrock (Anthropic)"
  enabled      = true
  base_url     = "https://bedrock-runtime.eu-west-1.amazonaws.com"

  settings = {
    bedrock = {
      model            = "eu.anthropic.claude-sonnet-5"
      small_fast_model = "eu.anthropic.claude-haiku-4-5-20251001-v1:0"
    }
  }

  depends_on = [coderd_license.this]
}

# Groups default to a $0 AI budget until a limit is explicitly set — without
# this, every AI Gateway request is refused outright. "Everyone"'s group ID
# is always the organization ID.
#
# depends_on: same license race as above.
resource "coderd_ai_group_budget" "everyone" {
  group_id    = data.coderd_organization.default.id
  spend_limit = 100000000 # $100/member/month

  depends_on = [coderd_license.this]
}
