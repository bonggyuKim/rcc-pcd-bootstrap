---
name: tmux-parallel-watch
description: Monitor multiple tmux sessions started for parallel jobs and report when all are finished. Use when running independent parallel tasks in tmux and the user wants guaranteed completion notifications.
---

Use this skill right after launching parallel tmux jobs.

## Runbook

1) Start tmux jobs first (one session per job).
2) Run watcher script with the target session names:

`bash ~/ObsidianVault/RemoteVault/99_Skills/tmux-parallel-watch/scripts/watch_tmux_sessions.sh <session1> <session2> ...`

3) When script exits:
- if exit code 0: all sessions completed
- if exit code 1: timeout hit before all sessions completed

4) Report completion summary to the user (finished sessions + timeout 여부).

## Defaults
- Poll interval: 15s
- Timeout: 60m

Override example:
`TMUX_WATCH_INTERVAL=10 TMUX_WATCH_TIMEOUT=5400 bash ~/ObsidianVault/RemoteVault/99_Skills/tmux-parallel-watch/scripts/watch_tmux_sessions.sh ch-a ch-b ch-c`

## Notes
- This watcher treats a tmux session as completed when the session no longer exists.
- If your jobs keep tmux sessions alive intentionally, do not use this watcher mode; use explicit completion markers instead.
