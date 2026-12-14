#!/usr/bin/env bash
# Switches kubectl to the team cluster's context. Source from any script
# that runs kubectl directly against it — Terraform's own providers set
# config_context explicitly and don't need this.

: "${TEAM_EKS_CLUSTER_NAME:?TEAM_EKS_CLUSTER_NAME must be set in .env}"

EXPECTED_CONTEXT="${TEAM_EKS_CLUSTER_NAME}-admin"

current=$(kubectl config current-context 2>/dev/null || echo "")

if [[ "${current}" != "${EXPECTED_CONTEXT}" ]]; then
  kubectl config use-context "${EXPECTED_CONTEXT}" >/dev/null
fi
