---
name: remotecc-runtime-ops
description: Deploy, restart, and recover the RemoteCC Discord control plane safely. Use when the task involves stable release install, dcserver launchd restart, runtime recovery, or protecting active tmux work sessions during Discord-based development.
---

Use this skill when the request is about RemoteCC deploy, restart, recover, launchd status, or keeping the Discord control plane stable while working from `remotecc-cc` / `remotecc-cdx`.

## Runtime topology

- Repo: `~/remotecc`
- Stable launchd job: `com.$(whoami).remotecc.dcserver`
- Stable wrapper: `~/.remotecc/bin/remotecc`
- Stable release path: `~/.remotecc/releases/current/remotecc`
- Install script: `~/remotecc/scripts/install-stable.sh`
- LaunchAgent plist: `~/Library/LaunchAgents/com.$(whoami).remotecc.dcserver.plist`
- Logs: `~/.remotecc/dcserver.stdout.log`, `~/.remotecc/dcserver.stderr.log`
- Active work sessions: `remoteCC-*` tmux sessions

## Guardrails

- 지속 실행용 control plane 을 `target/debug/remotecc --dcserver` 또는 `target/release/remotecc --dcserver`로 띄우지 않는다.
- dcserver 재시작은 `~/.remotecc/bin/remotecc --restart-dcserver` 또는 launchd `kickstart`만 사용한다.
- `remoteCC-*` tmux work session 은 사용자가 명시적으로 원하지 않는 한 죽이지 않는다.
- launchd 가 stable path 를 잡고 있는지 확인한다. 수동 디버그 프로세스가 control plane 을 대체하면 안 된다.
- 현재는 별도 rescue bot 이 없으므로, risky runtime edit 후에는 반드시 health/log 상태를 확인한다.

## Common operations

### Install stable release

```bash
cd ~/remotecc
./scripts/install-stable.sh
```

이 스크립트는 release binary 를 빌드하고 `~/.remotecc/releases/<timestamp>/remotecc` 에 설치한 뒤 `current` symlink 를 갱신한다.

### Restart dcserver

```bash
~/.remotecc/bin/remotecc --restart-dcserver
```

현재 구현은 launchd service `com.$(whoami).remotecc.dcserver`가 있으면 `kickstart -k` 경로를 우선 사용한다.

### Direct launchd recovery

```bash
launchctl kickstart -k gui/$(id -u)/com.$(whoami).remotecc.dcserver
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.$(whoami).remotecc.dcserver.plist
```

필요하면 `launchctl bootout ... || true` 후 다시 `bootstrap` 한다.

### Status and process inspection

```bash
launchctl print gui/$(id -u)/com.$(whoami).remotecc.dcserver | sed -n '1,100p'
pgrep -af -- '--dcserver'
ps -fp "$(pgrep -f -- '--dcserver' | head -n1)"
tmux ls 2>/dev/null | rg '^remoteCC' || true
```

### Log inspection

```bash
tail -n 80 ~/.remotecc/dcserver.stdout.log ~/.remotecc/dcserver.stderr.log
```

## Recovery playbook

1. `launchctl print` 로 job 이 있는지와 최근 exit 상태를 확인
2. `pgrep`/`ps` 로 실제 `--dcserver` 프로세스 경로가 stable release 인지 확인
3. 로그에서 bot ready, watcher restore, 직접 에러를 확인
4. launchd 가 없으면 `bootstrap -> kickstart`
5. 수동 `target/*/remotecc --dcserver` 가 떠 있으면 그 PID 만 내리고 launchd stable service 를 `kickstart`
6. restart 후 `remoteCC-*` tmux 세션이 유지되고 watcher 가 복원됐는지 로그에서 확인

## Output

- 현재 dcserver 가 어떤 실행 경로에서 올라왔는지 말한다
- restart/deploy/recovery 로직이 launchd 경로를 탔는지 말한다
- 살아 있는 `remoteCC-*` work session 수와 이상 여부를 짧게 요약한다
