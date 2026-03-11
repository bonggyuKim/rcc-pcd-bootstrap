# RCC + PCD Bootstrap

One-command setup for the **RemoteCC + PixelClawDashboard** stack — a Discord-based remote control plane for Claude Code and Codex CLI, with an agent dashboard.

## What This Does

This bootstrap installs and configures three components:

- **[RemoteCC (RCC)](https://github.com/itismyfield/RemoteCC)** — Rust-based Discord bot that lets you control Claude Code / Codex CLI sessions remotely from any Discord channel
- **[PixelClawDashboard (PCD)](https://github.com/itismyfield/PixelClawDashboard)** — Node.js web dashboard for monitoring agent status, with a Discord announce bot
- **Skills System** — Claude Code slash commands (symlinked from a central directory) for infrastructure management

```
Discord ←→ RemoteCC (Rust) ←→ Claude/Codex CLI ←→ tmux
                ↕
        PixelClawDashboard (Node.js) ←→ SQLite DB
                ↕
        Skills (symlinks) ←→ ~/.claude/commands/
```

## Supported Platforms

- **macOS** (Apple Silicon or Intel)
- **Windows** (via WSL2 — Ubuntu 22.04+ recommended)
- **Linux** (Ubuntu/Debian)

## Prerequisites

Before running the setup script, you need:

1. **Discord Bot Tokens** — Create bots at [Discord Developer Portal](https://discord.com/developers/applications)
   - Claude session bot (required)
   - Codex session bot (optional)
   - PCD announce bot (optional)
   - Enable **Message Content Intent** for each bot

2. **API Keys**
   - Anthropic API key for Claude Code
   - OpenAI API key for Codex (optional)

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
echo -e '[boot]\nsystemd=true' | sudo tee /etc/wsl.conf
# Restart WSL from PowerShell: wsl --shutdown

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

```bash
# Authenticate CLI tools
claude login
codex auth          # if installed

# Edit channel-to-role mapping
nano ~/.remotecc/role_map.json

# Verify services are running
curl localhost:8791/health                    # PCD health check
tail -20 ~/.remotecc/dcserver.stderr.log      # RCC logs
```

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
│   └── role_map.json            # Channel ↔ role mapping
├── .claude/
│   └── commands/                # Skill symlinks
├── .local/
│   ├── share/pixel-claw-dashboard/
│   │   └── current/             # Active PCD release
│   └── state/pixel-claw-dashboard/
│       ├── prod/                # Production DB
│       └── logs/                # Service logs
└── Library/LaunchAgents/        # macOS only
    └── .config/systemd/user/    # Linux only
```

## Ports

| Port | Service | Purpose |
|------|---------|---------|
| 8791 | PCD Production | Dashboard web UI + API |
| 8792 | PCD Preview | Development preview |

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

## Documentation

- [Distribution Guide](docs/distribution-guide.md) — Architecture, prerequisites, runtime structure
- [Installation Checklist](docs/installation-checklist.md) — Step-by-step manual tasks

## License

MIT — see [LICENSE](LICENSE)
