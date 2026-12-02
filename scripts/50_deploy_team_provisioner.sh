#!/usr/bin/env bash
# Deploy the EBS CSI driver + gp3 StorageClass and the Coder external
# provisioner onto the team cluster (terraform/cluster/team-provisioner).
# Needs: the team cluster (scripts/11_deploy_team_cluster.sh) and the
# provisioner key coderd_provisioner_key.team_demo mints (terraform/coderd,
# applied by this same task — coder-config) to already exist. Both are read
# via terraform_remote_state, not .env — no manual key handoff anymore.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
TF_DIR="${ROOT_DIR}/terraform/cluster/team-provisioner"
TEAM_TF_DIR="${ROOT_DIR}/terraform/cluster/team"

# shellcheck source=scripts/lib/colors.sh
source "${SCRIPT_DIR}/lib/colors.sh"

if [[ ! -f "${ROOT_DIR}/.env" ]]; then
  error ".env not found — run task infra first"
  exit 1
fi
set -a
# shellcheck source=/dev/null
source "${ROOT_DIR}/.env"
set +a

: "${AWS_PROFILE:?AWS_PROFILE must be set in .env}"

if [[ ! -f "${TEAM_TF_DIR}/terraform.tfstate" ]]; then
  error "Team cluster not found — run scripts/11_deploy_team_cluster.sh first"
  exit 1
fi

section "Initialising Terraform (terraform/cluster/team-provisioner)..."
terraform -chdir="${TF_DIR}" init -upgrade

section "Deploying EBS CSI driver, gp3 StorageClass, and the Coder provisioner..."
terraform -chdir="${TF_DIR}" apply -auto-approve

echo ""
info "Team provisioner deployed"
info "Confirm it registered: coder provisioners list (on the platform)"
