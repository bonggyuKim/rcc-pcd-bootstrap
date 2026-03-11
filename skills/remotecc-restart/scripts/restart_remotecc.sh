#!/usr/bin/env bash
set -euo pipefail

REMOTECC_BIN="${REMOTECC_BIN:-$HOME/.remotecc/bin/remotecc}"
REMOTECC_LABEL="${REMOTECC_LAUNCHD_LABEL:-com.$(whoami).remotecc.dcserver}"
WAIT_SECONDS="${REMOTECC_RESTART_WAIT:-20}"

current_tmux_session="$(tmux display-message -p '#S' 2>/dev/null || true)"
if [[ -n "$current_tmux_session" && "$current_tmux_session" == remoteCC-* ]]; then
  echo "REFUSE: do not restart dcserver from a RemoteCC work session ($current_tmux_session)" >&2
  exit 2
fi

if [[ ! -x "$REMOTECC_BIN" ]]; then
  echo "missing remotecc wrapper: $REMOTECC_BIN" >&2
  exit 1
fi

"$REMOTECC_BIN" --restart-dcserver

deadline=$(( $(date +%s) + WAIT_SECONDS ))
launchd_target="gui/$(id -u)/${REMOTECC_LABEL}"

while (( $(date +%s) < deadline )); do
  launchd_ok=0
  process_ok=0
  tmux_ok=0

  if launchctl print "$launchd_target" 2>/dev/null | grep -q "state = running"; then
    launchd_ok=1
  fi

  if ps -axo command | grep -F " --dcserver" | grep -F "remotecc" | grep -v grep >/dev/null; then
    process_ok=1
  fi

  if tmux has-session -t remoteCC 2>/dev/null; then
    tmux_ok=1
  fi

  if (( launchd_ok == 1 && process_ok == 1 )); then
    echo "REMOTECC_RESTART_OK mode=launchd label=${REMOTECC_LABEL}"
    exit 0
  fi

  if (( process_ok == 1 && tmux_ok == 1 )); then
    echo "REMOTECC_RESTART_OK mode=tmux session=remoteCC"
    exit 0
  fi

  sleep 1
done

echo "REMOTECC_RESTART_TIMEOUT label=${REMOTECC_LABEL}" >&2
launchctl print "$launchd_target" 2>/dev/null | sed -n '1,20p' >&2 || true
ps -axo pid,etime,command | awk '/remotecc --dcserver/ && $0 !~ /awk/' >&2 || true
exit 1
