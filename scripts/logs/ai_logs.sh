#!/usr/bin/env bash
# Export Coder AI Gateway sessions (prompts, token usage, per-thread detail)
# to data/ai-logs.json.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# shellcheck source=scripts/lib/colors.sh
source "${SCRIPT_DIR}/../lib/colors.sh"
# shellcheck source=scripts/lib/cluster_context.sh
source "${SCRIPT_DIR}/../lib/cluster_context.sh"
# shellcheck source=scripts/lib/port_forward.sh
source "${SCRIPT_DIR}/../lib/port_forward.sh"
# shellcheck source=scripts/lib/coder_api.sh
source "${SCRIPT_DIR}/../lib/coder_api.sh"

set -a
# shellcheck source=/dev/null
source "${ROOT_DIR}/.env"
set +a

: "${CODER_ADMIN_EMAIL:?CODER_ADMIN_EMAIL must be set in .env}"
: "${CODER_ADMIN_PASSWORD:?CODER_ADMIN_PASSWORD must be set in .env}"

mkdir -p "${ROOT_DIR}/data"

# /interceptions was the legacy pre-rename endpoint; current coderd (confirmed
# live against v2.36.5) serves this under /sessions — same route tree also
# answers at /api/v2/ai-gateway/sessions.
fetch_coder_json "/api/v2/aibridge/sessions?limit=100" \
  "${ROOT_DIR}/data/ai-logs.json" "AI Gateway sessions"
