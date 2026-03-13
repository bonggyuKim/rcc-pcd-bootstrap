# RCC + PCD Bootstrap

One-command setup for the **RemoteCC + PixelClawDashboard** stack — a Discord-based remote control plane for Claude Code and Codex CLI, with an agent dashboard.

## What This Does

This bootstrap installs and configures three components:

- **[RemoteCC (RCC)](https://github.com/itismyfield/RemoteCC)** — Rust-based Discord bot that lets you control Claude Code / Codex CLI sessions remotely from any Discord channel
- **[PixelClawDashboard (PCD)](https://github.com/itismyfield/PixelClawDashboard)** — Node.js web dashboard for monitoring agent status, with a Discord announce bot
- **Skills System** — Claude Code slash commands (symlinked from a central directory) for infrastructure management

## Architecture Overview

![RCC + PCD Architecture](docs/architecture-flow.png)

> [Excalidraw 원본](docs/architecture-flow.excalidraw) — Excalidraw 앱에서 열어 편집 가능

### Message Flow

```
1. Discord 사용자 메시지 → RCC Discord Bot 수신
2. RCC: channel ID → role_map.json → 에이전트 역할 결정 (-cc=Claude, -cdx=Codex)
3. RCC: prompt_builder가 7개 계층의 프롬프트를 조립
4. RCC: claude -p 또는 codex exec CLI 프로세스 생성 (tmux 세션)
5. CLI가 응답 생성 → RCC turn_bridge가 스트리밍으로 Discord에 전송
```

### Prompt Injection Layers

CLI에 전달되는 시스템 프롬프트는 7개 계층으로 구성됩니다:

| Layer | Source | Limit | Description |
|-------|--------|-------|-------------|
| 1 | `~/.claude/CLAUDE.md` | — | 전역 워크플로우 원칙 |
| 2 | `AGENTS.md` | 6K chars | 공유 에이전트 규칙 |
| 3 | `IDENTITY.md` | 12K chars | 역할별 정체성 (role_map → promptFile) |
| 4 | Shared Agent Memory | 3K chars | 교차 세션 메모리 (자동 관리) |
| 5 | Skills Catalog | — | manifest.json → `/skill-name` 목록 |
| 6 | Peer Agent Directory | — | 다른 에이전트 디렉토리 (협업용) |
| 7 | Project Memory | — | MEMORY.md + long-term-memory/ |

### PCD Integration

PCD는 에이전트 간 협업을 위한 오케스트레이션 허브입니다:

- **`POST /api/discord/send-target`** — 에이전트 간 메시지 전송 (명령봇 경유, 수신 에이전트가 응답)
- **dispatch-watcher** — `handoff/` 디렉토리 폴링 → 에이전트 자동 라우팅
- **round-table** — `/meeting start` → 다자간 회의 소환
- **WebSocket** — 대시보드 실시간 업데이트

> **두 종류의 Discord 봇**: 명령봇(에이전트 응답) vs 알림봇(정보 전달만, 에이전트 무반응)

## Supported Platforms

- **macOS** (Apple Silicon or Intel)
- **Windows** (via WSL2 — Ubuntu 22.04+ recommended)
- **Linux** (Ubuntu/Debian)

## Prerequisites

The setup script auto-installs most dependencies (Rust, Node.js, pnpm, tmux, etc.). You only need to prepare these beforehand:

1. **Discord Bot Tokens** — Create bots at [Discord Developer Portal](https://discord.com/developers/applications)
   - Claude session bot (required)
   - Codex session bot (optional)
   - PCD announce bot (optional)
   - For each bot: Bot tab → enable **Message Content Intent** (allows the bot to read message text)
   - OAuth2 → URL Generator → select `bot` + `applications.commands` → Bot Permissions: `Administrator`
   - Use the generated URL to invite each bot to your Discord server

2. **API Keys**
   - Anthropic API key for Claude Code — [Anthropic Console](https://console.anthropic.com/)
   - OpenAI API key for Codex (optional) — [OpenAI Platform](https://platform.openai.com/)

3. **Your Discord User ID** — Enable Developer Mode in Discord settings, right-click your profile → Copy User ID

4. **GitHub access** — `gh auth login` or SSH key configured

See [docs/installation-checklist.md](docs/installation-checklist.md) for the complete checklist.

## Quick Start

### macOS

```bash
git clone https://github.com/itismyfield/rcc-pcd-bootstrap.git
cd rcc-pcd-bootstrap
bash setup.sh
```

### Windows (WSL2)

```powershell
# In PowerShell (Admin):
wsl --install -d Ubuntu-24.04
```

```bash
# In WSL2 terminal:
# Enable systemd (required for background services)
# Check if already configured:
grep -q 'systemd=true' /etc/wsl.conf 2>/dev/null || \
  echo -e '[boot]\nsystemd=true' | sudo tee -a /etc/wsl.conf
# Restart WSL from PowerShell: wsl --shutdown, then reopen WSL

# Then:
git clone https://github.com/itismyfield/rcc-pcd-bootstrap.git
cd rcc-pcd-bootstrap
bash setup.sh
```

## What the Setup Script Does

The script auto-detects your OS and runs 9 phases:

1. **System packages** — Homebrew (macOS) or apt (Linux/WSL2)
2. **AI CLI tools** — Claude Code, Codex CLI
3. **Discord config** — Interactive token input → generates `bot_settings.json` and `.env`
4. **Clone repos** — RemoteCC and PixelClawDashboard from GitHub
5. **Build** — `cargo build --release` for RCC, `pnpm build` for PCD
6. **Directories** — Creates all runtime directories
7. **Skills** — Symlinks skill files to `~/.claude/commands/`
8. **Services** — LaunchAgent (macOS) or systemd user units (Linux/WSL2)
9. **Verification** — Health checks, service status, symlink validation

Options:
```bash
bash setup.sh --dry-run      # Preview without changes
bash setup.sh --skip-build   # Skip build phase
bash setup.sh --help         # Show help
```

## After Setup

Follow these steps in order:

### 1. Authenticate CLI tools
```bash
claude login
codex auth          # if installed
```

### 2. Verify services are running
```bash
# macOS
launchctl list | grep remotecc        # RCC service status
launchctl list | grep pixelclaw       # PCD service status

# Linux / WSL2
systemctl --user status remotecc-dcserver
systemctl --user status pixelclaw-dashboard

# Check logs for errors
tail -20 ~/.remotecc/dcserver.stderr.log

# PCD health check (should return OK)
curl localhost:8791/health
```

### 3. Create channel-to-role mapping
See [Agent & Memory Configuration](#agent--memory-configuration) below for the full `role_map.json` schema.

### 4. Test in Discord
Send a test message in one of your bot channels. The bot should respond.

### Service Management

**macOS:**
```bash
# Restart RCC
launchctl kickstart -k gui/$(id -u)/com.$(whoami).remotecc.dcserver

# Restart PCD
launchctl kickstart -k gui/$(id -u)/com.pixelclaw.dashboard
```

**Linux / WSL2:**
```bash
# Restart RCC
systemctl --user restart remotecc-dcserver

# Restart PCD
systemctl --user restart pixelclaw-dashboard
```

## Included Skills

This repo includes 10 infrastructure skills for managing the RCC+PCD stack. After setup, they're available as `/skill-name` in Claude Code.

| Skill | Purpose |
|-------|---------|
| `skill-sync` | Deploy skills from central directory to Claude Code via symlinks |
| `pcd-runtime-ops` | Deploy, restart, and recover PCD |
| `remotecc-restart` | Restart RCC Discord bot server |
| `remotecc-runtime-ops` | Full RCC lifecycle management (deploy, restart, recover) |
| `rcc-release` | Build and deploy RCC from dev to production |
| `send-agent-message` | Send messages between agent channels via PCD API |
| `local-agent-session` | Open agent session in local terminal |
| `cross-validation` | Cross-validate plans between Codex and Claude |
| `orchestration-state-snapshot` | Capture runtime state snapshot for backup |
| `tmux-parallel-watch` | Monitor parallel tmux jobs for completion |

See [skills/](skills/) for individual skill documentation.

## Directory Structure (After Install)

```
$HOME/
├── remotecc/                    # RCC source code
├── PixelClawDashboard/          # PCD source code
├── .remotecc/                   # RCC runtime
│   ├── bin/remotecc             # Binary (symlink → releases/current)
│   ├── bot_settings.json        # Discord bot config
│   ├── role_map.json            # Channel ↔ role mapping
│   ├── role-context/            # Agent identity prompts
│   │   ├── mac-mini.md
│   │   └── pmd.md
│   └── shared_agent_memory/     # Auto-managed cross-session memory
│       └── pmd.json
├── .claude/
│   ├── CLAUDE.md                # Global workflow instructions
│   └── commands/                # Skill symlinks
├── .local/
│   ├── share/pixel-claw-dashboard/
│   │   └── current/             # Active PCD release
│   └── state/pixel-claw-dashboard/
│       ├── prod/                # Production DB
│       └── logs/                # Service logs
├── Library/LaunchAgents/        # macOS only
└── .config/systemd/user/        # Linux only
```

## Ports

| Port | Service | Purpose |
|------|---------|---------|
| 8791 | PCD Production | Dashboard web UI + API |
| 8792 | PCD Preview | Development preview |

## Agent & Memory Configuration

After the basic setup, configure agent identities and memory to get the most out of the multi-agent workflow.

### 1. role_map.json — Channel ↔ Agent Mapping

Create `~/.remotecc/role_map.json` to bind Discord channels to agent roles:

```json
{
  "byChannelId": {
    "<YOUR_CHANNEL_ID_1>": {
      "roleId": "mac-mini",
      "promptFile": "~/.remotecc/role-context/mac-mini.md"
    },
    "<YOUR_CHANNEL_ID_2>": {
      "roleId": "pmd",
      "promptFile": "~/.remotecc/role-context/pmd.md",
      "provider": "claude",
      "workspace": "~/my-project"
    }
  },
  "fallbackByChannelName": {
    "enabled": true
  },
  "byChannelName": {
    "td-cc": {
      "roleId": "td",
      "promptFile": "~/.remotecc/role-context/td.md"
    }
  },
  "meeting": {
    "available_agents": [
      { "role_id": "pmd", "display_name": "Project Manager", "keywords": ["planning", "schedule"] },
      { "role_id": "td", "display_name": "Tech Director", "keywords": ["architecture", "code"] }
    ],
    "summary_agent": "pmd"
  }
}
```

Fields per binding:
- `roleId` (required) — Unique agent identifier
- `promptFile` (required) — Path to the agent's identity/prompt file
- `provider` (optional) — Force `"claude"` or `"codex"` for this channel
- `workspace` (optional) — Working directory override

To find a channel ID: Enable Discord Developer Mode → right-click channel → "Copy Channel ID".

### 2. role-context — Agent Identity Files

Place agent identity/prompt files in `~/.remotecc/role-context/`:

```
~/.remotecc/role-context/
├── mac-mini.md          # Main control agent
├── pmd.md               # Project manager agent
├── td.md                # Tech director agent
└── ...
```

Each file is a markdown prompt (max 12,000 chars) that defines the agent's role, responsibilities, and behavioral guidelines. RCC injects this as a `[Channel Role Binding]` section in the system prompt.

Example `pmd.md`:
```markdown
You are the Project Manager agent.
- Track project milestones and blockers
- Coordinate between agents via send-agent-message
- Write status reports in Korean
```

### 3. shared_agent_memory — Cross-Session Memory

RCC automatically maintains `~/.remotecc/shared_agent_memory/{role_id}.json` for each agent. This stores recent conversation turns (up to 40) and shares context across sessions:

- When an agent has both Claude and Codex sessions, cross-provider turns are shared
- Up to 6 recent turns (6,000 chars) are injected as `[Shared Agent Memory]` in system prompts
- No manual setup needed — files are created automatically on first use

### 4. Claude Code Memory & Project Config

```
~/.claude/
├── CLAUDE.md                        # Global workflow instructions
├── settings.json                    # Global Claude Code settings
└── projects/
    └── -Users-<you>-<project>/
        └── CLAUDE.md                # Project-specific instructions
```

- **`~/.claude/CLAUDE.md`** — Global instructions applied to all Claude Code sessions. Set your language preference, work principles, and reporting format here.
- **Project CLAUDE.md** — Created per-project by Claude Code. Add project-specific conventions and architecture notes.

## Troubleshooting

**RCC not starting:**
```bash
# macOS
launchctl list | grep remotecc
# Linux
systemctl --user status remotecc-dcserver
# Check logs
tail -20 ~/.remotecc/dcserver.stderr.log
```

**PCD not responding:**
```bash
curl localhost:8791/health
lsof -i :8791
tail -20 ~/.local/state/pixel-claw-dashboard/logs/prod.err.log
```

**Skills not showing in Claude Code:**
```bash
ls -la ~/.claude/commands/
# Re-run skill sync
python3 skills/skill-sync/scripts/sync_skills.py --central skills/ --verbose
```

## (Optional) Recommended Obsidian Vault Structure

> 아래는 CookingHeart 프로젝트에서 사용하는 구성 예시입니다. **필수가 아닌 선택사항**이며, 자신의 프로젝트에 맞게 변경하거나 생략할 수 있습니다.

에이전트 프롬프트와 스킬을 Obsidian Vault에서 관리하면 버전 관리, 검색, 에이전트 간 공유가 편리합니다:

```
ObsidianVault/RemoteVault/          # (선택) 에이전트 관리용 볼트
├── agents/
│   ├── _shared/                    # 모든 에이전트가 공유하는 프롬프트
│   │   ├── AGENTS.md               # 에이전트 레지스트리
│   │   └── cookingheart.md         # 프로젝트 공유 컨텍스트
│   └── {role-id}/                  # 에이전트별 디렉토리
│       ├── identity/IDENTITY.md    # 역할 정의 (→ role_map.json promptFile)
│       ├── MEMORY.md               # 자동 메모리 인덱스
│       └── long-term-memory/       # 장기 메모리 파일
└── 99_Skills/                      # 스킬 중앙 저장소
    ├── manifest.json               # 스킬 목록 (RCC가 로드)
    └── {skill-name}/SKILL.md       # 개별 스킬 정의
```

### (Optional) Recommended Skills for Orchestration

> 아래 스킬들은 다중 에이전트 운영 시 유용하지만, **기본 RCC+PCD 사용에는 필수가 아닙니다.**

| Skill | Purpose |
|-------|---------|
| `skill-sync` | 중앙 스킬 디렉토리 → Claude/Codex 심링크 배포 |
| `send-agent-message` | PCD API 경유 에이전트 간 메시지 전송 |
| `pcd-runtime-ops` | PCD 배포/재시작/복구 |
| `remotecc-runtime-ops` | RCC 배포/재시작/복구 |
| `create-issue` | PMD 포맷스펙 GitHub 이슈 생성 |
| `cross-validation` | Codex-Claude 교차검증 (계획 품질 개선) |

## Documentation

- [Architecture Diagram (Excalidraw)](docs/architecture-flow.excalidraw) — 메시지 흐름 & 프롬프트 주입 계층 다이어그램
- [Distribution Guide](docs/distribution-guide.md) — Architecture, prerequisites, runtime structure
- [Installation Checklist](docs/installation-checklist.md) — Step-by-step manual tasks

## License

MIT — see [LICENSE](LICENSE)
