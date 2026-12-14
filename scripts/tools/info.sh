#!/usr/bin/env bash
# Display Coder access URL, admin credentials, and live cluster state.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck source=scripts/lib/colors.sh
source "${SCRIPT_DIR}/../lib/colors.sh"

set -a
# shellcheck source=/dev/null
source "${ROOT_DIR}/.env"
set +a
# shellcheck source=scripts/lib/cluster_context.sh
source "${SCRIPT_DIR}/../lib/cluster_context.sh"
# shellcheck source=scripts/lib/port_forward.sh
source "${SCRIPT_DIR}/../lib/port_forward.sh"

INIT_FILE="${ROOT_DIR}/coder-init.json"

section "Coder on EKS — Connection Info"

if [[ -f "${INIT_FILE}" ]]; then
  ACCESS_URL=$(jq -r '.access_url'   "${INIT_FILE}")
  ADMIN_EMAIL=$(jq -r '.admin_email' "${INIT_FILE}")
  echo "  URL (VPC-internal): ${ACCESS_URL}"
  echo "  Email:               ${ADMIN_EMAIL}"
  echo "  Password:            (see .env → CODER_ADMIN_PASSWORD)"
  echo ""
  info "For browser/CLI access from outside the VPC, run: task port-forward"
  warn "GitHub \"Login with GitHub\" button opens a blank popup (internal-only access URL)."
  warn "Authenticate instead at: http://localhost:${CODER_PORT_FORWARD_LOCAL_PORT}/external-auth/github"
else
  warn "coder-init.json not found — run: task init"
fi

echo ""
section "EKS Cluster: ${EKS_CLUSTER_NAME:-unknown}"
echo "  RDS: ${RDS_ENDPOINT:-unknown}"

echo ""
section "Pods (coder namespace)"
kubectl get pods -n coder 2>/dev/null || warn "coder namespace not found"

echo ""
section "Coder service"
kubectl get svc coder -n coder 2>/dev/null || warn "coder service not found"

echo ""
info "Export logs: task audit-logs | task ai-logs | task connection-logs"
echo ""
