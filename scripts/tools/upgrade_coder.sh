#!/usr/bin/env bash
# Upgrade Coder to the latest (or a specified) version via Terraform.
# Usage: upgrade_coder.sh [TARGET_VERSION]
#   TARGET_VERSION — optional, e.g. 2.34.6. Defaults to the latest GitHub release.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
TF_DIR="${ROOT_DIR}/terraform/coder"

# shellcheck source=scripts/lib/colors.sh
source "${SCRIPT_DIR}/../lib/colors.sh"
# shellcheck source=scripts/lib/cluster_context.sh
source "${SCRIPT_DIR}/../lib/cluster_context.sh"

if [[ ! -f "${ROOT_DIR}/.env" ]]; then
  error ".env not found"
  exit 1
fi
set -a
# shellcheck source=/dev/null
source "${ROOT_DIR}/.env"
set +a

: "${CODER_VERSION:?CODER_VERSION must be set in .env}"
: "${CODER_ACCESS_URL:?CODER_ACCESS_URL must be set in .env — run task coder first}"
: "${TF_VAR_postgres_admin_password:?TF_VAR_postgres_admin_password must be set in .env}"
: "${GITHUB_OAUTH_CLIENT_ID:?GITHUB_OAUTH_CLIENT_ID must be set in .env}"

CURRENT_VERSION="${CODER_VERSION}"

# ── Resolve target version ─────────────────────────────────────────────────────
if [[ -n "${1:-}" ]]; then
  TARGET_VERSION="${1#v}"
  info "Target version specified: ${TARGET_VERSION}"
else
  section "Fetching latest Coder release..."
  TARGET_VERSION=$(curl -sf https://api.github.com/repos/coder/coder/releases/latest \
    | python3 -c "import sys,json; print(json.load(sys.stdin)['tag_name'].lstrip('v'))")
  info "Latest release: v${TARGET_VERSION}"
fi

if [[ "${CURRENT_VERSION}" == "${TARGET_VERSION}" ]]; then
  info "Already on v${CURRENT_VERSION} — nothing to do"
  exit 0
fi

info "Upgrading Coder: v${CURRENT_VERSION} → v${TARGET_VERSION}"

# Larger version jumps run more migrations and are more likely to hit a known
# issue (Coder's upgrade best practices doc names v2.26.0->v2.27.8 as one
# example) — not something this script can check for every release, just a
# nudge to look before a big jump.
CURRENT_MINOR="$(echo "${CURRENT_VERSION}" | cut -d. -f2)"
TARGET_MINOR="$(echo "${TARGET_VERSION}" | cut -d. -f2)"
if (( TARGET_MINOR - CURRENT_MINOR >= 3 )); then
  warn "Jumping ${TARGET_MINOR - CURRENT_MINOR} minor versions — check"
  warn "https://coder.com/changelog and the upgrade best-practices doc for"
  warn "known issues on this specific path before continuing."
fi

# Coder's own upgrade best practices (coder.com/docs/install/operate/upgrade/best-practices):
# with replicaCount=2 (HA), connections from still-running old pods can block
# the new pod from acquiring the exclusive locks a migration needs. Scale to
# zero first for a clean cutover — the Helm release re-declares replicaCount=2
# on apply, so pods come back up without a separate scale-back step.
section "Scaling Coder to 0 replicas before upgrading (avoids migration lock contention)..."
kubectl scale deployment/coder -n coder --replicas=0
kubectl wait --for=delete pod -l app.kubernetes.io/name=coder -n coder --timeout=2m 2>/dev/null || true

# ── Terraform apply ────────────────────────────────────────────────────────────
section "Applying Terraform (terraform/coder)..."
terraform -chdir="${TF_DIR}" init -upgrade
terraform -chdir="${TF_DIR}" apply \
  -var="coder_access_url=${CODER_ACCESS_URL}" \
  -var="coder_version=${TARGET_VERSION}" \
  -var="github_oauth_client_id=${GITHUB_OAUTH_CLIENT_ID}" \
  -auto-approve

# ── Wait for rollout ───────────────────────────────────────────────────────────
# Coder's docs: large upgrades typically take 4-7 minutes; >15 minutes with no
# sign of lock contention warrants contacting Coder support.
section "Waiting for rollout..."
if ! kubectl rollout status deployment/coder -n coder --timeout=10m; then
  error "Rollout did not complete — checking for a stuck migration (see Coder's"
  error "'Recover from failed database migrations' doc):"
  kubectl get events --field-selector involvedObject.name=coder -n coder --sort-by=.lastTimestamp | tail -20
  kubectl logs -l app.kubernetes.io/name=coder -n coder --previous --tail=50 2>/dev/null || true
  exit 1
fi

# ── Update .env ────────────────────────────────────────────────────────────────
sed -i '' "s|^CODER_VERSION=.*|CODER_VERSION=${TARGET_VERSION}|" "${ROOT_DIR}/.env"
info ".env updated: CODER_VERSION=${TARGET_VERSION}"

echo ""
info "Coder upgraded to v${TARGET_VERSION}"
info "The local coder CLI may now be a version behind — reinstall from the server if commands start failing:"
info "  curl -fsSL \${LOCAL_CODER_URL}/install.sh | sh"
