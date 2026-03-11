---
name: remotecc-restart
description: Restart the RemoteCC Discord bot server using the current launchd-managed runtime. Use when the user asks to restart RemoteCC, or after RemoteCC stable binary updates that require a restart.
---

Use this skill to restart the RemoteCC Discord bot server.

## When to use
- After RemoteCC stable binary (`~/.remotecc/bin/remotecc`) is updated
- When the user says "RemoteCC 재시작해줘" or similar

## Execution

Prefer the launchd-managed control plane. Do not restart from a `remoteCC-*` work session.

Run:
```bash
bash ~/ObsidianVault/RemoteVault/99_Skills/remotecc-restart/scripts/restart_remotecc.sh
```

This flow:
1. Calls `~/.remotecc/bin/remotecc --restart-dcserver`
2. Prefers launchd kickstart when the label `com.$(whoami).remotecc.dcserver` is loaded
3. Falls back to tmux verification only if the runtime is not launchd-managed
4. Verifies restart by checking launchd and/or the `remotecc --dcserver` process

## Output requirements
- Report success/failure of the restart
- If the command fails, include the error output

## Notes
- Do not use this from a `remoteCC-*` work session
- Prefer `~/.remotecc/bin/remotecc` over repo build output
- Current stable label: `com.$(whoami).remotecc.dcserver`
