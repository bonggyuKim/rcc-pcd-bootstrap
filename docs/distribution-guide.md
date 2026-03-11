# 인프라 배포 가이드

> 다른 사용자에게 RCC + PCD + Skills 스택을 설치하기 위한 종합 가이드

## 아키텍처 개요

```
Discord ←→ RemoteCC (Rust, dcserver) ←→ Claude/Codex CLI ←→ tmux
                ↕
        PixelClawDashboard (Node.js) ←→ SQLite DB
                ↕
        Obsidian Vault (99_Skills/) ←→ ~/.claude/commands/ (symlink)
```

### 3개 핵심 컴포넌트

| 컴포넌트 | 기술 | 역할 |
|----------|------|------|
| RemoteCC (RCC) | Rust + Serenity | Discord에서 Claude/Codex CLI 원격 제어 |
| PixelClawDashboard (PCD) | Node.js + React + SQLite | 에이전트 대시보드 + Discord 공지봇 |
| Skills System | Obsidian + symlinks | 스킬 중앙 관리 및 배포 |

---

## 사전 요구사항

### 지원 플랫폼
- macOS (Apple Silicon 또는 Intel)
- Windows (WSL2) — Ubuntu 22.04+ 권장
- Linux (Ubuntu/Debian 계열)

### 필수 소프트웨어
- macOS: Homebrew / WSL2: apt
- Node.js 25+
- pnpm
- Rust toolchain (rustup)
- gh (GitHub CLI)
- Python 3
- tmux

### 선택 소프트웨어
- `gog` — Google Calendar CLI (스케줄 스킬용)
- `remindctl` — Apple Reminders CLI (리마인더 스킬용)
- Obsidian + Obsidian Sync (볼트 동기화용, git sync로 대체 가능)

### 필요한 시크릿 (6개)

| 시크릿 | 용도 | 발급처 |
|--------|------|--------|
| Discord Bot Token (Claude) | RCC dcserver | Discord Developer Portal |
| Discord Bot Token (Codex) | RCC dcserver (선택) | Discord Developer Portal |
| Discord Announce Bot Token | PCD 공지봇 | Discord Developer Portal |
| Anthropic API Key | Claude Code | Anthropic Console |
| OpenAI API Key | Codex CLI (선택) | OpenAI Platform |
| Owner Discord User ID | 권한 관리 | Discord 설정 → 개발자 모드 |

---

## 설치 절차

> 사람이 직접 해야 하는 작업 목록은 [Installation Checklist](installation-checklist.md) 참조

### 원클릭 설치

```bash
bash ~/ObsidianVault/RemoteVault/99_Skills/_shared/scripts/bootstrap-setup.sh
```

스크립트가 OS를 자동 감지하여 macOS/WSL2/Linux에 맞게 실행:

1. **시스템 패키지** — macOS: Homebrew / WSL2: apt
2. **AI CLI** — Claude Code, Codex 설치
3. **Discord 설정** — 토큰 입력 → bot_settings.json, .env 생성
4. **저장소 클론** — RemoteCC, PCD
5. **빌드** — RCC cargo build, PCD pnpm build
6. **디렉토리** — 필수 런타임 디렉토리 생성
7. **스킬** — skill-sync로 symlink 배포
8. **서비스 등록** — macOS: LaunchAgent / WSL2: systemd user unit
9. **검증** — 헬스체크, 서비스 상태, symlink 확인

### 수동 설치

각 단계를 개별로 실행하려면 `--help` 참조.

---

## Discord 서버 셋업

### 필요한 봇 (최소 2개, 권장 3개)

1. **Claude Bot** — RCC가 Claude Code 세션을 제어하는 봇
2. **Codex Bot** (선택) — RCC가 Codex 세션을 제어하는 봇
3. **Announce Bot** — PCD가 에이전트 채널에 메시지를 보내는 봇

### 봇 생성 방법

1. https://discord.com/developers/applications 접속
2. New Application → 이름 입력
3. Bot 탭 → Reset Token → 토큰 복사
4. **Privileged Gateway Intents**: Message Content Intent 활성화
5. OAuth2 → URL Generator → bot + applications.commands 선택
6. Bot Permissions: Administrator 선택
7. 생성된 URL로 서버에 봇 초대

### 채널 구조 (권장)

```
📁 에이전트
  ├── #pmd-cc     (프로젝트 매니저)
  ├── #td-cc      (테크니컬 디렉터)
  ├── #dd-cc      (게임 디자이너)
  ├── #qad-cc     (QA 디렉터)
  ├── ...
📁 개인
  ├── #오비서-cc
  ├── #요비서-cc
📁 일반
  ├── #mac-mini   (메인 제어)
```

---

## 스킬 분류

### 범용 스킬 (즉시 사용 가능, 11개)
- anything-to-notebooklm, digest, doc, excalidraw-diagram, naver-shopping
- pdf, screenshot, send-agent-message, speech, spreadsheet, transcribe

### 인프라 스킬 (경로 포터블화 완료, 12개)
- skill-sync, pcd-runtime-ops, rcc-release, remotecc-restart, remotecc-runtime-ops
- md-source-relocator, cross-validation, devstack-updater, local-agent-session
- orchestration-state-snapshot, tmux-parallel-watch, create-issue

### 프로젝트/개인 스킬 (커스터마이징 필요)
- cookingheart-* (CookingHeart 프로젝트 전용)
- family-* / banchan-* (가족 자동화 전용)
- coupang-cart-routine, gdd-review

---

## 런타임 구조

### 디렉토리 맵

```
$HOME/
├── remotecc/                    # RCC 소스코드
├── PixelClawDashboard/          # PCD 소스코드
├── ObsidianVault/RemoteVault/   # Obsidian 볼트 (source of truth)
│   ├── 99_Skills/               # 스킬 중앙 저장소
│   └── agents/                  # 에이전트 identity/memory
├── .remotecc/                   # RCC 런타임
│   ├── bin/remotecc             # 바이너리 (symlink → releases/current)
│   ├── bot_settings.json        # Discord 봇 설정
│   ├── role_map.json            # 채널↔역할 매핑
│   └── role-context/            # 에이전트 프롬프트 (symlink → agents/)
├── .claude/
│   ├── commands/                # 스킬 symlinks → 99_Skills/
│   └── CLAUDE.md                # 전역 워크플로우 설정
├── .local/
│   ├── share/pixel-claw-dashboard/
│   │   ├── current/             # PCD 활성 릴리즈 (symlink)
│   │   └── releases/            # 릴리즈 히스토리
│   └── state/pixel-claw-dashboard/
│       ├── prod/                # 프로덕션 DB
│       └── logs/                # 서비스 로그
└── Library/LaunchAgents/
    ├── com.*.remotecc.dcserver.plist
    └── com.pixelclaw.dashboard.plist
```

### 포트

| 포트 | 서비스 | 용도 |
|------|--------|------|
| 8791 | PCD Production | 대시보드 웹 UI + API |
| 8792 | PCD Preview | 개발용 프리뷰 |

---

## 운영

### 서비스 관리

**macOS:**
```bash
launchctl kickstart -k gui/$(id -u)/com.$(whoami).remotecc.dcserver
launchctl kickstart -k gui/$(id -u)/com.pixelclaw.dashboard
```

**WSL2 / Linux:**
```bash
systemctl --user restart remotecc-dcserver
systemctl --user restart pixelclaw-dashboard
```

**로그 확인 (공통):**
```bash
tail -f ~/.remotecc/dcserver.stderr.log
tail -f ~/.local/state/pixel-claw-dashboard/logs/prod.err.log
```

### 업데이트

```bash
# RCC 업데이트
cd ~/remotecc && git pull && bash scripts/install-stable.sh

# PCD 업데이트
cd ~/PixelClawDashboard && git pull && bash scripts/runtime/deploy-stable-release.sh

# 스킬 동기화
python3 ~/ObsidianVault/RemoteVault/99_Skills/skill-sync/scripts/sync_skills.py \
  --central ~/ObsidianVault/RemoteVault/99_Skills --verbose
```

---

## 트러블슈팅

### RCC dcserver 안 뜸
1. `launchctl list | grep remotecc` — 서비스 상태 확인
2. `cat ~/.remotecc/dcserver.stderr.log | tail -20` — 에러 로그
3. Discord 토큰 만료 여부 확인

### PCD 접속 안 됨
1. `curl localhost:8791/health` — 헬스체크
2. `lsof -i :8791` — 포트 사용 확인
3. `.env` 파일 존재 및 토큰 유효성 확인

### 스킬이 안 보임
1. `ls -la ~/.claude/commands/` — symlink 확인
2. `skill-sync` 재실행
3. Claude Code 재시작 (`claude` 재실행)

---

## 변경 이력

- 2026-03-11: 초안 작성 (하드코딩 경로 제거 + 부트스트랩 스크립트)
- 2026-03-11: WSL2/Linux 지원 추가 (apt + systemd)
