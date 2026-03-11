#!/bin/bash
set -euo pipefail

ROLE_ID="${1:?Usage: open_local_agent.sh <roleId> <mac-mini|mac-book> [claude|codex] [new|pick|headless] [channelName|channelId]}"
MACHINE="${2:?Usage: open_local_agent.sh <roleId> <mac-mini|mac-book> [claude|codex] [new|pick|headless] [channelName|channelId]}"
PROVIDER="${3:-claude}"
MODE="${4:-continue}"
CHANNEL_HINT="${5:-}"

AGENTS_ROOT="${AGENTS_ROOT:-$HOME/.remotecc/role-context}"
ROLE_MAP="$HOME/.remotecc/role_map.json"
IDENTITY="${AGENTS_ROOT}/${ROLE_ID}.md"
# Terminal emulator: Ghostty if available, else fallback to macOS Terminal.app / xterm
if [[ -x "/Applications/Ghostty.app/Contents/MacOS/ghostty" ]]; then
  TERMINAL_CMD="/Applications/Ghostty.app/Contents/MacOS/ghostty"
elif command -v ghostty &>/dev/null; then
  TERMINAL_CMD="ghostty"
elif [[ -d "/System/Applications/Utilities/Terminal.app" ]]; then
  TERMINAL_CMD="open -a Terminal"
else
  TERMINAL_CMD="xterm"
fi

sanitize_session_suffix() {
  local raw="$1"
  local sanitized
  sanitized=$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')
  printf '%s' "${sanitized:-session}"
}

SESSION_NAME="local-${ROLE_ID}"
if [[ -n "$CHANNEL_HINT" ]]; then
  SESSION_NAME="${SESSION_NAME}-$(sanitize_session_suffix "$CHANNEL_HINT")"
fi

# --- Validate ---
if [[ ! -f "$IDENTITY" ]]; then
  echo "ERROR: IDENTITY.md not found for ${ROLE_ID}" >&2
  exit 1
fi

if [[ -z "$MACHINE" ]]; then
  echo "ERROR: machine name is required" >&2
  exit 1
fi

if [[ "$PROVIDER" != "claude" && "$PROVIDER" != "codex" ]]; then
  echo "ERROR: provider must be claude or codex" >&2
  exit 1
fi

# --- Resolve workspace from role_map.json ---
WORKSPACE=$(ROLE_ID="$ROLE_ID" PROVIDER="$PROVIDER" CHANNEL_HINT="$CHANNEL_HINT" ROLE_MAP="$ROLE_MAP" python3 - <<'PY'
import json
import os
import sys

role_id = os.environ["ROLE_ID"]
provider = os.environ["PROVIDER"]
channel_hint = os.environ.get("CHANNEL_HINT", "")
role_map = os.environ["ROLE_MAP"]

with open(role_map) as f:
    data = json.load(f)

def print_workspace(entry):
    if not entry:
        return False
    workspace = entry.get("workspace")
    if workspace:
        print(workspace)
        return True
    return False

# 1) Exact channel match wins.
if channel_hint:
    for section in ("byChannelId", "byChannelName"):
        entry = data.get(section, {}).get(channel_hint)
        if print_workspace(entry):
            sys.exit(0)

# 2) Provider-specific match by roleId, useful when cc/cdx split by claude/codex.
provider_matches = []
for entry in data.get("byChannelId", {}).values():
    if entry.get("roleId") == role_id and entry.get("provider") == provider and entry.get("workspace"):
        provider_matches.append(entry["workspace"])
if provider_matches:
    print(provider_matches[0])
    sys.exit(0)

# 3) Any workspace for the roleId.
for section in ("byChannelId", "byChannelName"):
    for entry in data.get(section, {}).values():
        if entry.get("roleId") == role_id and entry.get("workspace"):
            print(entry["workspace"])
            sys.exit(0)

print(os.path.expanduser("~"))
PY
)

# --- Resolve effective session mode (headless uses continue internally) ---
SESSION_MODE="$MODE"
[[ "$MODE" == "headless" ]] && SESSION_MODE="continue"

# --- Build CLI command per provider ---
if [[ "$PROVIDER" == "claude" ]]; then
  case "$SESSION_MODE" in
    new)  CLI_CMD="claude --append-system-prompt \"\$(cat '${IDENTITY}')\" --dangerously-skip-permissions" ;;
    pick) CLI_CMD="claude --resume --dangerously-skip-permissions" ;;
    *)    CLI_CMD="claude --continue --dangerously-skip-permissions" ;;
  esac
else
  case "$SESSION_MODE" in
    new)  CLI_CMD="codex --dangerously-bypass-approvals-and-sandbox \"\$(cat '${IDENTITY}')\"" ;;
    pick) CLI_CMD="codex resume --dangerously-bypass-approvals-and-sandbox" ;;
    *)    CLI_CMD="codex --dangerously-bypass-approvals-and-sandbox" ;;
  esac
fi

# --- Determine if target is local ---
CURRENT_HOST=$(hostname | tr '[:upper:]' '[:lower:]')
IS_LOCAL=false
[[ "$CURRENT_HOST" == *mini* && "$MACHINE" == "mac-mini" ]] && IS_LOCAL=true
[[ "$CURRENT_HOST" == *book* && "$MACHINE" == "mac-book" ]] && IS_LOCAL=true

# --- Setup commands (tmux session + provider CLI) ---
SETUP="
tmux kill-session -t '${SESSION_NAME}' 2>/dev/null || true
tmux new-session -d -s '${SESSION_NAME}' -c '${WORKSPACE}'
tmux send-keys -t '${SESSION_NAME}' '${CLI_CMD}' Enter
"

# --- Label for output ---
LABEL="continue (latest)"
[[ "$MODE" == "new" ]] && LABEL="new"
[[ "$MODE" == "pick" ]] && LABEL="pick (picker)"
[[ "$MODE" == "headless" ]] && LABEL="headless (tmux only)"

# --- Launch ---
if $IS_LOCAL; then
  eval "$SETUP"
  if [[ "$MODE" != "headless" ]]; then
    if [[ "$TERMINAL_CMD" == "open -a Terminal" ]]; then
      $TERMINAL_CMD tmux attach-session -t "${SESSION_NAME}" &
    else
      nohup $TERMINAL_CMD -e tmux attach-session -t "${SESSION_NAME}" &>/dev/null &
    fi
  fi
  echo "OK: ${SESSION_NAME} (${PROVIDER}, ${LABEL}) on ${MACHINE} (local)"
else
  REMOTE_PREFIX="export PATH=/opt/homebrew/bin:/usr/local/bin:\$PATH;"
  REMOTE_SETUP="${REMOTE_PREFIX} ${SETUP}"
  ssh "$MACHINE" "zsh -lc $(printf '%q' "$REMOTE_SETUP")"
  if [[ "$MODE" != "headless" ]]; then
    REMOTE_ATTACH="${REMOTE_PREFIX} nohup ${TERMINAL_CMD} -e tmux attach-session -t '${SESSION_NAME}' &>/dev/null &"
    ssh "$MACHINE" "zsh -lc $(printf '%q' "$REMOTE_ATTACH")"
  fi
  echo "OK: ${SESSION_NAME} (${PROVIDER}, ${LABEL}) on ${MACHINE} (remote)"
fi
