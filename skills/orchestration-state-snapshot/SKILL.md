---
name: orchestration-state-snapshot
description: Capture a sanitized snapshot of current orchestration runtime state for backup/history. Use when taking a launchd + PCD + RemoteCC snapshot manually.
---

Use this skill for runtime snapshot backups.

## Current implementation

Run:

`python3 ~/ObsidianVault/RemoteVault/99_Skills/orchestration-state-snapshot/scripts/snapshot_orchestration_state.py`

## What it currently captures
- sanitized RemoteCC role map / bot settings
- launchd plist snapshots for orchestration jobs
- PCD runtime summary from SQLite

## Runbook
1. Run the script exactly once.
2. If it exits non-zero, report a one-line error summary.
3. If it succeeds, report the important result line only.
