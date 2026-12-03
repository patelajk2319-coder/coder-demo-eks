#!/usr/bin/env bash
# Persistent kubectl port-forward to Coder (its LoadBalancer is internal-only).
# Source, then call ensure_coder_port_forward / stop_coder_port_forward.
# Tracked via a PID file so it survives the script that started it.

CODER_PORT_FORWARD_LOCAL_PORT="${CODER_PORT_FORWARD_LOCAL_PORT:-8080}"
CODER_PORT_FORWARD_PID_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/.coder-port-forward.pid"

_coder_port_forward_running() {
  [[ -f "${CODER_PORT_FORWARD_PID_FILE}" ]] && kill -0 "$(cat "${CODER_PORT_FORWARD_PID_FILE}")" 2>/dev/null
}

_coder_port_forward_healthy() {
  curl -sf -m 3 "http://localhost:${CODER_PORT_FORWARD_LOCAL_PORT}/healthz" &>/dev/null
}

# Matches only our own exact tunnel command, never an unrelated process that
# happens to be using this port.
_coder_port_forward_command_pattern() {
  echo "kubectl port-forward -n coder svc/coder ${CODER_PORT_FORWARD_LOCAL_PORT}:80"
}

# Starts the port-forward if not already running and healthy, and leaves it
# running for subsequent commands (task port-forward-stop, or another 'task
# init' run).
ensure_coder_port_forward() {
  if _coder_port_forward_healthy; then
    # Already working, tracked or not — adopt whichever PID actually owns
    # it so stop_coder_port_forward can find it later.
    if ! _coder_port_forward_running; then
      local real_pid
      real_pid="$(pgrep -f "$(_coder_port_forward_command_pattern)" | head -1)"
      [[ -n "${real_pid}" ]] && echo "${real_pid}" > "${CODER_PORT_FORWARD_PID_FILE}"
    fi
    info "Port-forward already running and healthy"
    return 0
  fi

  # Not healthy — clear out any stale or broken instance (tracked or not)
  # before starting a fresh one.
  pkill -f "$(_coder_port_forward_command_pattern)" 2>/dev/null || true
  rm -f "${CODER_PORT_FORWARD_PID_FILE}"
  sleep 1

  kubectl port-forward -n coder svc/coder "${CODER_PORT_FORWARD_LOCAL_PORT}:80" \
    >/dev/null 2>&1 &
  disown
  echo "$!" > "${CODER_PORT_FORWARD_PID_FILE}"

  for _ in $(seq 1 30); do
    _coder_port_forward_healthy && return 0
    _coder_port_forward_running || break
    sleep 1
  done

  error "kubectl port-forward to svc/coder did not become ready"
  stop_coder_port_forward
  return 1
}

stop_coder_port_forward() {
  if _coder_port_forward_running; then
    kill "$(cat "${CODER_PORT_FORWARD_PID_FILE}")" 2>/dev/null
  fi
  rm -f "${CODER_PORT_FORWARD_PID_FILE}"
}
