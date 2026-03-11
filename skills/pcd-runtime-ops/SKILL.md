---
name: pcd-runtime-ops
description: Deploy, restart, and recover the PixelClawDashboard runtime safely. Use when the task touches PCD production or preview operations, launchd restarts, port 8791/8792 issues, or stable release promotion from Discord.
---

Use this skill when the request is about PCD deploy, restart, recover, launchd status, or prod/preview runtime safety.

## Runtime topology

- Repo: `~/PixelClawDashboard`
- Prod launchd: `com.pixelclaw.dashboard`
- Preview launchd: `com.pixelclaw.dashboard.preview`
- Prod runtime path: `~/.local/share/pixel-claw-dashboard/current`
- Prod port: `8791`
- Preview port: `8792`
- Prod DB: `~/.local/state/pixel-claw-dashboard/prod/pixel-claw-dashboard.sqlite`
- Preview DB: `~/.local/state/pixel-claw-dashboard/preview/pixel-claw-dashboard.sqlite`
- Deploy script: `~/PixelClawDashboard/scripts/runtime/deploy-stable-release.sh`
- Logs:
  - prod: `~/.local/state/pixel-claw-dashboard/logs/prod.out.log`, `~/.local/state/pixel-claw-dashboard/logs/prod.err.log`
  - preview: `~/.local/state/pixel-claw-dashboard/logs/preview.out.log`, `~/.local/state/pixel-claw-dashboard/logs/preview.err.log`

## Guardrails

- 개발 검증은 가능하면 preview `8792`에서 먼저 한다.
- Prod `8791`에는 수동 long-running server를 남기지 않는다.
- Prod/preview 재시작은 launchd로 한다. ad-hoc background process를 남기지 않는다.
- `8791` 충돌 시에는 먼저 listener를 확인하고, launchd가 아닌 수동 프로세스만 내린다.

## Common operations

### Promote prod

```bash
cd ~/PixelClawDashboard
./scripts/runtime/deploy-stable-release.sh
```

이 스크립트는 build, smoke health check(`8793`), stable symlink promote, prod launchd kickstart를 한 번에 수행한다.

### Restart prod

```bash
launchctl kickstart -k gui/$(id -u)/com.pixelclaw.dashboard
```

### Restart preview

```bash
launchctl kickstart -k gui/$(id -u)/com.pixelclaw.dashboard.preview
```

### If a launchd job is missing

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.pixelclaw.dashboard.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.pixelclaw.dashboard.preview.plist
```

필요하면 `launchctl bootout ... || true` 후 다시 `bootstrap` 한다.

### Health checks

```bash
curl -fsS http://127.0.0.1:8791/health
curl -fsS http://127.0.0.1:8792/health
```

### Listener and launchd inspection

```bash
lsof -nP -iTCP:8791 -sTCP:LISTEN
lsof -nP -iTCP:8792 -sTCP:LISTEN
launchctl print gui/$(id -u)/com.pixelclaw.dashboard | sed -n '1,80p'
launchctl print gui/$(id -u)/com.pixelclaw.dashboard.preview | sed -n '1,80p'
```

### Log inspection

```bash
tail -n 80 ~/.local/state/pixel-claw-dashboard/logs/prod.out.log ~/.local/state/pixel-claw-dashboard/logs/prod.err.log
tail -n 80 ~/.local/state/pixel-claw-dashboard/logs/preview.out.log ~/.local/state/pixel-claw-dashboard/logs/preview.err.log
```

## Recovery playbook

1. `curl`로 `8791`/`8792` health 확인
2. `lsof`로 실제 listener 확인
3. `launchctl print`로 prod/preview job 상태 확인
4. 로그에서 `EADDRINUSE` 같은 직접 원인 확인
5. Prod `8791`이 수동 프로세스에 점유됐다면 그 PID만 내리고 prod를 `kickstart`
6. launchd job이 없거나 꼬였으면 `bootout -> bootstrap -> kickstart`

## Output

- 어떤 경로가 prod/preview를 실제로 serving 중인지 말한다
- 실행한 restart/deploy/recovery 명령을 짧게 요약한다
- 수동으로 내린 PID가 있으면 명시한다
