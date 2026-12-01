#!/usr/bin/env bash
# Ensure kubectl is pointing at the team cluster's context, not the
# platform's — source this file from any script that runs kubectl directly
# against terraform/cluster/team (Terraform's own kubernetes/helm providers
# set config_context explicitly and don't need this).

: "${TEAM_EKS_CLUSTER_NAME:?TEAM_EKS_CLUSTER_NAME must be set in .env}"

EXPECTED_CONTEXT="${TEAM_EKS_CLUSTER_NAME}-admin"

current=$(kubectl config current-context 2>/dev/null || echo "")

if [[ "${current}" != "${EXPECTED_CONTEXT}" ]]; then
  kubectl config use-context "${EXPECTED_CONTEXT}" >/dev/null
fi
