#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: $0 <tmux-session> [tmux-session ...]" >&2
  exit 2
fi

INTERVAL="${TMUX_WATCH_INTERVAL:-15}"
TIMEOUT="${TMUX_WATCH_TIMEOUT:-3600}"
START_TS=$(date +%s)

sessions=("$@")

echo "[tmux-watch] watching sessions: ${sessions[*]}"
echo "[tmux-watch] interval=${INTERVAL}s timeout=${TIMEOUT}s"

is_alive() {
  local s="$1"
  tmux has-session -t "$s" 2>/dev/null
}

while true; do
  now=$(date +%s)
  elapsed=$((now - START_TS))

  alive=()
  done_sessions=()
  for s in "${sessions[@]}"; do
    if is_alive "$s"; then
      alive+=("$s")
    else
      done_sessions+=("$s")
    fi
  done

  if [[ ${#alive[@]} -eq 0 ]]; then
    echo "[tmux-watch] all sessions finished in ${elapsed}s"
    echo "[tmux-watch] done: ${done_sessions[*]}"
    exit 0
  fi

  if (( elapsed >= TIMEOUT )); then
    echo "[tmux-watch] timeout after ${elapsed}s" >&2
    echo "[tmux-watch] still running: ${alive[*]}" >&2
    exit 1
  fi

  echo "[tmux-watch] elapsed=${elapsed}s running=${alive[*]}"
  sleep "$INTERVAL"
done
