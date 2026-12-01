#!/usr/bin/env bash
# Deploy the team's own VPC, EKS cluster, CloudWatch logs, and the peering
# connection back to the platform (terraform/cluster/team — pure AWS, no
# kubernetes/helm provider, matching terraform/core-infra's own split).
# Requires terraform/core-infra to already be applied — peering.tf reads its
# VPC/cluster via terraform_remote_state.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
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

: "${EKS_CLUSTER_NAME:?EKS_CLUSTER_NAME missing — run scripts/10_deploy_core_infra.sh first}"

section "Initialising Terraform (terraform/cluster/team)..."
terraform -chdir="${TEAM_TF_DIR}" init -upgrade

section "Deploying team VPC, EKS cluster, CloudWatch logs, and platform peering..."
terraform -chdir="${TEAM_TF_DIR}" apply -auto-approve

TEAM_EKS_CLUSTER_NAME=$(terraform -chdir="${TEAM_TF_DIR}" output -raw cluster_name)

section "Writing kubeconfig..."
# --region is required here — this cluster is deliberately not in the AWS
# CLI/profile's default region.
aws eks update-kubeconfig \
  --name "${TEAM_EKS_CLUSTER_NAME}" \
  --region eu-west-2 \
  --alias "${TEAM_EKS_CLUSTER_NAME}-admin"

info "EKS context '${TEAM_EKS_CLUSTER_NAME}-admin' written to kubeconfig"

section "Verifying cluster connectivity..."
# shellcheck source=scripts/lib/team_cluster_context.sh
source "${SCRIPT_DIR}/lib/team_cluster_context.sh"
if ! kubectl wait --for=condition=Ready node --all --timeout=120s; then
  error "Nodes did not reach Ready — check 'kubectl get nodes' before retrying"
  exit 1
fi
kubectl get nodes

section "Updating .env with the team cluster name..."
if grep -q "^TEAM_EKS_CLUSTER_NAME=" "${ROOT_DIR}/.env"; then
  sed -i '' "s|^TEAM_EKS_CLUSTER_NAME=.*|TEAM_EKS_CLUSTER_NAME=${TEAM_EKS_CLUSTER_NAME}|" "${ROOT_DIR}/.env"
else
  echo "TEAM_EKS_CLUSTER_NAME=${TEAM_EKS_CLUSTER_NAME}" >> "${ROOT_DIR}/.env"
fi

echo ""
info "Team cluster is ready"
info "Its provisioner deploys later, as part of: task coder-config"
