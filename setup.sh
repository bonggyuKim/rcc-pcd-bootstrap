#!/bin/bash
# =============================================================================
# bootstrap-setup.sh
# RCC + PCD + Skills 인프라 부트스트랩 설치 스크립트
#
# 새 Mac에서 전체 개발/운영 스택을 설정하는 인터랙티브 스크립트
# - RemoteCC (RCC): Rust 기반 Discord 봇 서버 (원격 CLI 제어)
# - PixelClawDashboard (PCD): Node.js 웹 대시보드 + Discord announce 봇
# - Skills 시스템: Obsidian vault 기반 스킬 배포 (심링크)
# - Launchd 서비스: RCC dcserver, PCD 백그라운드 서비스
#
# 사용법:
#   ./bootstrap-setup.sh            # 전체 설치
#   ./bootstrap-setup.sh --dry-run  # 미리보기 (실제 변경 없음)
#   ./bootstrap-setup.sh --skip-build  # 빌드 단계 건너뛰기
#
# =============================================================================
set -euo pipefail

# =============================================================================
# 글로벌 변수
# =============================================================================
SCRIPT_VERSION="1.0.0"
DRY_RUN=false
SKIP_BUILD=false

# 경로 정의 (하드코딩 금지 — $HOME 기반)
REMOTECC_DIR="$HOME/remotecc"
REMOTECC_CONFIG_DIR="$HOME/.remotecc"
PCD_DIR="$HOME/PixelClawDashboard"
PCD_SHARE_DIR="$HOME/.local/share/pixel-claw-dashboard"
PCD_STATE_DIR="$HOME/.local/state/pixel-claw-dashboard"
# Skills: bootstrap repo 내에서 실행 시 로컬 skills/ 사용
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -d "$SCRIPT_DIR/skills" ]]; then
    SKILLS_DIR="$SCRIPT_DIR/skills"
else
    SKILLS_DIR=""
    # Skills directory not found — skill sync will be skipped in Phase 7
fi
CLAUDE_COMMANDS_DIR="$HOME/.claude/commands"

# GitHub 저장소
RCC_REPO="https://github.com/itismyfield/RemoteCC.git"
PCD_REPO="https://github.com/itismyfield/PixelClawDashboard.git"

# OS 및 아키텍처 감지
ARCH="$(uname -m)"
OS_TYPE="$(uname -s)"

IS_MACOS=false
IS_LINUX=false
IS_WSL=false

if [[ "$OS_TYPE" == "Darwin" ]]; then
    IS_MACOS=true
elif [[ "$OS_TYPE" == "Linux" ]]; then
    IS_LINUX=true
    if grep -qi microsoft /proc/version 2>/dev/null; then
        IS_WSL=true
    fi
fi

if $IS_MACOS; then
    if [[ "$ARCH" == "arm64" ]]; then
        HOMEBREW_PREFIX="/opt/homebrew"
    else
        HOMEBREW_PREFIX="/usr/local"
    fi
    LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
    SYSTEMD_USER_DIR=""
else
    HOMEBREW_PREFIX=""
    LAUNCH_AGENTS_DIR=""
    SYSTEMD_USER_DIR="$HOME/.config/systemd/user"
fi

# =============================================================================
# 색상 및 출력 유틸
# =============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

# 성공/실패/경고 카운터
PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[PASS]${NC} $1"; ((PASS_COUNT++)); }
warn()    { echo -e "${YELLOW}[WARN]${NC} $1"; ((WARN_COUNT++)); }
fail()    { echo -e "${RED}[FAIL]${NC} $1"; ((FAIL_COUNT++)); }
skip()    { echo -e "${DIM}[SKIP]${NC} $1"; ((SKIP_COUNT++)); }
header()  { echo -e "\n${BOLD}${CYAN}═══════════════════════════════════════════════════════════════${NC}"; echo -e "${BOLD}${CYAN}  $1${NC}"; echo -e "${BOLD}${CYAN}═══════════════════════════════════════════════════════════════${NC}"; }
divider() { echo -e "${DIM}───────────────────────────────────────────────────────────────${NC}"; }

# dry-run 모드에서 명령 실행 (실제 실행 안 함)
run() {
    if $DRY_RUN; then
        echo -e "${DIM}  [DRY-RUN] $*${NC}"
    else
        "$@"
    fi
}

# 사용자 확인 (Y/n)
confirm() {
    local prompt="$1"
    local default="${2:-y}"
    if [[ "$default" == "y" ]]; then
        prompt="$prompt [Y/n]: "
    else
        prompt="$prompt [y/N]: "
    fi
    read -rp "$prompt" answer
    answer="${answer:-$default}"
    [[ "$answer" =~ ^[Yy] ]]
}

# 명령어 존재 확인
has_cmd() {
    command -v "$1" >/dev/null 2>&1
}

# =============================================================================
# 인자 파싱
# =============================================================================
parse_args() {
    for arg in "$@"; do
        case "$arg" in
            --dry-run)
                DRY_RUN=true
                echo -e "${YELLOW}${BOLD}>>> DRY-RUN 모드: 실제 변경 없이 미리보기만 합니다 <<<${NC}"
                ;;
            --skip-build)
                SKIP_BUILD=true
                info "빌드 단계를 건너뜁니다"
                ;;
            --help|-h)
                echo "사용법: $0 [옵션]"
                echo ""
                echo "옵션:"
                echo "  --dry-run      실제 변경 없이 미리보기만"
                echo "  --skip-build   빌드 단계 건너뛰기 (이미 빌드된 경우)"
                echo "  --help         도움말 표시"
                exit 0
                ;;
            *)
                echo "알 수 없는 옵션: $arg"
                echo "$0 --help 으로 사용법을 확인하세요"
                exit 1
                ;;
        esac
    done
}

# =============================================================================
# Phase 1: 시스템 사전 요구사항
# =============================================================================
phase_1_prerequisites() {
    header "Phase 1: 시스템 사전 요구사항 확인 및 설치"

    if $IS_MACOS; then
        _phase_1_macos
    elif $IS_LINUX; then
        _phase_1_linux
    else
        fail "지원하지 않는 OS: $OS_TYPE"
        return
    fi

    # --- Node.js 버전 확인 (공통) ---
    if has_cmd node; then
        local node_major
        node_major="$(node --version | sed 's/v\([0-9]*\).*/\1/')"
        if (( node_major < 25 )); then
            local upgrade_hint="패키지 매니저로 업데이트하세요"
            $IS_MACOS && upgrade_hint="'brew upgrade node'로 업데이트하세요"
            warn "Node.js $node_major 감지. 25+ 권장. $upgrade_hint"
        fi
    fi

    # --- Rust 툴체인 (공통) ---
    divider
    info "Rust 툴체인 확인"
    if has_cmd rustc; then
        success "Rust 설치됨: $(rustc --version)"
    else
        info "Rust 설치 중... (rustup)"
        run curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
        if ! $DRY_RUN; then
            # PATH에 cargo 추가 (현재 세션 + 이후 명령)
            export PATH="$HOME/.cargo/bin:$PATH"
            [[ -f "$HOME/.cargo/env" ]] && source "$HOME/.cargo/env"
        fi
        success "Rust 설치 완료"
    fi
}

# --- macOS 패키지 설치 ---
_phase_1_macos() {
    # Homebrew
    divider
    info "Homebrew 확인"
    if has_cmd brew; then
        success "Homebrew 이미 설치됨: $(brew --version | head -1)"
    else
        info "Homebrew 설치 중..."
        run /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        if [[ "$ARCH" == "arm64" ]] && ! $DRY_RUN; then
            echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> "$HOME/.zprofile"
            eval "$($HOMEBREW_PREFIX/bin/brew shellenv)"
        fi
        success "Homebrew 설치 완료"
    fi

    # 필수 패키지
    local required_packages=("node" "pnpm" "gh" "python3" "tmux")
    divider
    info "필수 패키지 확인"
    for pkg in "${required_packages[@]}"; do
        if has_cmd "$pkg"; then
            success "$pkg 설치됨: $(_get_pkg_version "$pkg")"
        else
            local brew_name="$pkg"
            [[ "$pkg" == "python3" ]] && brew_name="python@3"
            info "$pkg 설치 중... (brew install $brew_name)"
            run brew install "$brew_name"
            success "$pkg 설치 완료"
        fi
    done

    # 선택 패키지 (macOS 전용)
    local optional_packages=("gog" "remindctl")
    divider
    info "선택 패키지 확인 (macOS 전용)"
    for pkg in "${optional_packages[@]}"; do
        if has_cmd "$pkg"; then
            success "$pkg 설치됨 (선택)"
        else
            if confirm "  $pkg 를 설치할까요? (선택사항)"; then
                run brew install "$pkg"
                success "$pkg 설치 완료"
            else
                skip "$pkg 건너뜀"
            fi
        fi
    done
}

# --- Linux/WSL2 패키지 설치 ---
_phase_1_linux() {
    divider
    if $IS_WSL; then
        info "WSL2 환경 감지됨"
    else
        info "Linux 환경 감지됨"
    fi

    # apt 업데이트
    info "패키지 목록 업데이트..."
    run sudo apt-get update -qq

    # 필수 패키지
    local apt_packages=("build-essential" "curl" "git" "tmux" "python3" "python3-pip")
    divider
    info "필수 시스템 패키지 확인"
    for pkg in "${apt_packages[@]}"; do
        if dpkg -s "$pkg" >/dev/null 2>&1; then
            success "$pkg 설치됨"
        else
            info "$pkg 설치 중... (apt install)"
            run sudo apt-get install -y -qq "$pkg"
            success "$pkg 설치 완료"
        fi
    done

    # Node.js (NodeSource 또는 nvm)
    divider
    info "Node.js 확인"
    if has_cmd node; then
        success "Node.js 설치됨: $(node --version)"
    else
        info "Node.js 설치 중... (NodeSource)"
        if ! $DRY_RUN; then
            curl -fsSL https://deb.nodesource.com/setup_lts.x | sudo -E bash -
            sudo apt-get install -y -qq nodejs
        else
            echo -e "${DIM}  [DRY-RUN] NodeSource setup + apt install nodejs${NC}"
        fi
        success "Node.js 설치 완료"
    fi

    # pnpm
    divider
    info "pnpm 확인"
    if has_cmd pnpm; then
        success "pnpm 설치됨: $(pnpm --version)"
    else
        info "pnpm 설치 중..."
        run npm install -g pnpm
        success "pnpm 설치 완료"
    fi

    # GitHub CLI
    divider
    info "GitHub CLI 확인"
    if has_cmd gh; then
        success "gh 설치됨: $(gh --version | head -1)"
    else
        info "gh 설치 중..."
        if ! $DRY_RUN; then
            curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
            echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
            sudo apt-get update -qq
            sudo apt-get install -y -qq gh
        else
            echo -e "${DIM}  [DRY-RUN] GitHub CLI apt 설치${NC}"
        fi
        success "gh 설치 완료"
    fi

    # WSL2 systemd 확인
    if $IS_WSL; then
        divider
        info "WSL2 systemd 확인"
        if systemctl --user status >/dev/null 2>&1; then
            success "systemd 활성화됨"
        else
            warn "systemd 비활성 상태. /etc/wsl.conf에 [boot] systemd=true 추가 후 WSL 재시작 필요"
            info "  echo -e '[boot]\\nsystemd=true' | sudo tee /etc/wsl.conf"
            info "  PowerShell에서: wsl --shutdown && wsl"
        fi
    fi
}

# 패키지 버전 출력 헬퍼
_get_pkg_version() {
    case "$1" in
        node)    node --version 2>/dev/null || echo '?' ;;
        pnpm)    pnpm --version 2>/dev/null || echo '?' ;;
        gh)      gh --version 2>/dev/null | head -1 || echo '?' ;;
        python3) python3 --version 2>/dev/null || echo '?' ;;
        tmux)    tmux -V 2>/dev/null || echo '?' ;;
        *)       echo '?' ;;
    esac
}

# =============================================================================
# Phase 2: Claude Code / Codex CLI
# =============================================================================
phase_2_cli_tools() {
    header "Phase 2: Claude Code / Codex CLI"

    # --- Claude Code ---
    divider
    info "Claude Code 확인"
    if has_cmd claude || [[ -f "$HOME/.local/bin/claude" ]]; then
        local claude_path
        claude_path="$(which claude 2>/dev/null || echo "$HOME/.local/bin/claude")"
        success "Claude Code 설치됨: $claude_path"
    else
        info "Claude Code 설치 중..."
        run npm install -g @anthropic-ai/claude-code
        if has_cmd claude || [[ -f "$HOME/.local/bin/claude" ]]; then
            success "Claude Code 설치 완료"
        else
            warn "Claude Code 설치 후 'claude login' 으로 인증하세요"
        fi
    fi

    # --- Codex ---
    divider
    info "Codex CLI 확인"
    if has_cmd codex; then
        success "Codex 설치됨: $(which codex)"
    else
        if confirm "  Codex CLI를 설치할까요?"; then
            run npm install -g @openai/codex
            success "Codex 설치 완료"
        else
            skip "Codex 건너뜀"
        fi
    fi
}

# =============================================================================
# Phase 3: Discord 설정 (인터랙티브)
# =============================================================================
phase_3_discord_setup() {
    header "Phase 3: Discord 봇 설정"

    # 기존 설정 존재 확인
    if [[ -f "$REMOTECC_CONFIG_DIR/bot_settings.json" ]]; then
        info "기존 bot_settings.json 발견: $REMOTECC_CONFIG_DIR/bot_settings.json"
        if ! confirm "  Discord 설정을 다시 구성할까요?" "n"; then
            skip "Discord 설정 건너뜀 (기존 설정 유지)"
            return
        fi
    fi

    if $DRY_RUN; then
        info "[DRY-RUN] Discord 토큰 입력을 건너뜁니다"
        return
    fi

    echo ""
    echo -e "${BOLD}Discord 봇 토큰을 입력해주세요.${NC}"
    echo -e "${DIM}(Discord Developer Portal > Bot > Token 에서 확인)${NC}"
    echo ""

    # --- Claude 세션용 봇 토큰 (필수) ---
    local claude_token=""
    while [[ -z "$claude_token" ]]; do
        read -rp "  Claude 세션용 Discord Bot Token (필수): " claude_token
        if [[ -z "$claude_token" ]]; then
            echo -e "  ${RED}토큰은 필수입니다${NC}"
        fi
    done

    # --- Codex 세션용 봇 토큰 (선택) ---
    local codex_token=""
    read -rp "  Codex 세션용 Discord Bot Token (선택, Enter로 건너뛰기): " codex_token

    # --- PCD Announce 봇 토큰 ---
    local announce_token=""
    read -rp "  PCD Announce Bot Token (선택, Enter로 건너뛰기): " announce_token

    # --- Owner/Allowed User ID ---
    local owner_id=""
    while [[ -z "$owner_id" ]]; do
        read -rp "  Owner Discord User ID (필수): " owner_id
    done

    local allowed_ids=""
    read -rp "  Allowed Discord User IDs (쉼표 구분, 비우면 owner만): " allowed_ids

    # Allowed IDs 배열 구성
    local allowed_ids_json="[$owner_id"
    if [[ -n "$allowed_ids" ]]; then
        IFS=',' read -ra extra_ids <<< "$allowed_ids"
        for id in "${extra_ids[@]}"; do
            id="$(echo "$id" | xargs)"  # 공백 제거
            if [[ "$id" != "$owner_id" ]]; then
                allowed_ids_json="$allowed_ids_json, $id"
            fi
        done
    fi
    allowed_ids_json="$allowed_ids_json]"

    # Allowed Bot IDs 입력 (선택)
    local bot_ids=""
    read -rp "  Allowed Bot IDs (쉼표 구분, 비우면 비워둠): " bot_ids
    local bot_ids_json="[]"
    if [[ -n "$bot_ids" ]]; then
        bot_ids_json="["
        IFS=',' read -ra bid_arr <<< "$bot_ids"
        local first=true
        for bid in "${bid_arr[@]}"; do
            bid="$(echo "$bid" | xargs)"
            if $first; then
                bot_ids_json="$bot_ids_json$bid"
                first=false
            else
                bot_ids_json="$bot_ids_json, $bid"
            fi
        done
        bot_ids_json="$bot_ids_json]"
    fi

    # --- 디렉토리 생성 ---
    mkdir -p "$REMOTECC_CONFIG_DIR"

    # --- 기존 파일 백업 ---
    if [[ -f "$REMOTECC_CONFIG_DIR/bot_settings.json" ]]; then
        local backup_name="bot_settings.json.bak.$(date +%Y%m%d-%H%M%S)"
        cp "$REMOTECC_CONFIG_DIR/bot_settings.json" "$REMOTECC_CONFIG_DIR/$backup_name"
        info "기존 설정 백업: $backup_name"
    fi

    # --- bot_settings.json 생성 ---
    # 랜덤 세션 ID 생성
    local claude_session_id
    claude_session_id="discord_$(openssl rand -hex 8)"

    local settings_json="{
  \"$claude_session_id\": {
    \"allowed_bot_ids\": $bot_ids_json,
    \"allowed_tools\": [
      \"Bash\", \"Read\", \"Edit\", \"Write\", \"Glob\", \"Grep\",
      \"Task\", \"TaskOutput\", \"TaskStop\",
      \"WebFetch\", \"WebSearch\", \"NotebookEdit\", \"Skill\",
      \"TaskCreate\", \"TaskGet\", \"TaskUpdate\", \"TaskList\"
    ],
    \"allowed_user_ids\": $allowed_ids_json,
    \"last_remotes\": {},
    \"last_sessions\": {},
    \"owner_user_id\": $owner_id,
    \"provider\": \"claude\",
    \"token\": \"$claude_token\"
  }"

    # Codex 세션 추가 (토큰이 있는 경우)
    if [[ -n "$codex_token" ]]; then
        local codex_session_id
        codex_session_id="discord_$(openssl rand -hex 8)"
        settings_json="$settings_json,
  \"$codex_session_id\": {
    \"allowed_bot_ids\": $bot_ids_json,
    \"allowed_tools\": [
      \"Bash\", \"Read\", \"Edit\", \"Write\", \"Glob\", \"Grep\",
      \"Task\", \"TaskOutput\", \"TaskStop\",
      \"WebFetch\", \"WebSearch\", \"NotebookEdit\", \"Skill\",
      \"TaskCreate\", \"TaskGet\", \"TaskUpdate\", \"TaskList\"
    ],
    \"allowed_user_ids\": $allowed_ids_json,
    \"last_remotes\": {},
    \"last_sessions\": {},
    \"owner_user_id\": $owner_id,
    \"provider\": \"codex\",
    \"token\": \"$codex_token\"
  }"
    fi

    settings_json="$settings_json
}"

    echo "$settings_json" > "$REMOTECC_CONFIG_DIR/bot_settings.json"
    chmod 600 "$REMOTECC_CONFIG_DIR/bot_settings.json"
    success "bot_settings.json 생성 완료 (권한: 600)"

    # --- PCD .env 생성 ---
    local session_auth_token
    session_auth_token="$(openssl rand -base64 32)"

    if [[ -f "$PCD_DIR/.env" ]]; then
        local env_backup="env.bak.$(date +%Y%m%d-%H%M%S)"
        cp "$PCD_DIR/.env" "$PCD_DIR/$env_backup"
        info "기존 .env 백업: $env_backup"
    fi

    mkdir -p "$PCD_DIR"
    if [[ -n "$announce_token" ]]; then
        cat > "$PCD_DIR/.env" << ENVEOF
# PCD Server Configuration
# Discord announce bot token for forwarding CEO messages to agent channels
DISCORD_ANNOUNCE_BOT_TOKEN=$announce_token

# PCD API authentication token (for send-target endpoint etc.)
SESSION_AUTH_TOKEN=$session_auth_token
ENVEOF
        success "PCD .env 생성 완료 (Announce 봇 + SESSION_AUTH_TOKEN)"
    else
        cat > "$PCD_DIR/.env" << ENVEOF
# PCD Server Configuration
# Discord announce bot token — not configured (agent messaging disabled)
# DISCORD_ANNOUNCE_BOT_TOKEN=

# PCD API authentication token (for send-target endpoint etc.)
SESSION_AUTH_TOKEN=$session_auth_token
ENVEOF
        success "PCD .env 생성 완료 (SESSION_AUTH_TOKEN만, Announce 봇 미설정)"
    fi
    chmod 600 "$PCD_DIR/.env"
    info "생성된 SESSION_AUTH_TOKEN: $session_auth_token"
}

# =============================================================================
# Phase 4: 저장소 클론
# =============================================================================
phase_4_clone_repos() {
    header "Phase 4: 저장소 클론"

    # --- RemoteCC ---
    divider
    info "RemoteCC 저장소 확인"
    if [[ -d "$REMOTECC_DIR/.git" ]]; then
        success "RemoteCC 이미 존재: $REMOTECC_DIR"
        if ! $DRY_RUN; then
            pushd "$REMOTECC_DIR" > /dev/null
            local rcc_branch
            rcc_branch="$(git branch --show-current 2>/dev/null || echo '?')"
            info "  현재 브랜치: $rcc_branch"
            info "  최신 코드 가져오는 중..."
            git pull --ff-only 2>/dev/null && success "  git pull 완료" || warn "  git pull 실패 (수동 확인 필요)"
            popd > /dev/null
        fi
    else
        info "RemoteCC 클론 중..."
        run git clone "$RCC_REPO" "$REMOTECC_DIR"
        success "RemoteCC 클론 완료: $REMOTECC_DIR"
    fi

    # --- PixelClawDashboard ---
    divider
    info "PixelClawDashboard 저장소 확인"
    if [[ -d "$PCD_DIR/.git" ]]; then
        success "PCD 이미 존재: $PCD_DIR"
        if ! $DRY_RUN; then
            pushd "$PCD_DIR" > /dev/null
            local pcd_branch
            pcd_branch="$(git branch --show-current 2>/dev/null || echo '?')"
            info "  현재 브랜치: $pcd_branch"
            info "  최신 코드 가져오는 중..."
            git pull --ff-only 2>/dev/null && success "  git pull 완료" || warn "  git pull 실패 (수동 확인 필요)"
            popd > /dev/null
        fi
    else
        info "PCD 클론 중..."
        run git clone "$PCD_REPO" "$PCD_DIR"
        success "PCD 클론 완료: $PCD_DIR"
    fi
}

# =============================================================================
# Phase 5: 빌드 및 설치
# =============================================================================
phase_5_build_install() {
    header "Phase 5: 빌드 및 설치"

    if $SKIP_BUILD; then
        skip "빌드 단계 건너뜀 (--skip-build 플래그)"
        return
    fi

    # --- RCC 빌드 ---
    divider
    info "RemoteCC 빌드"
    if [[ ! -d "$REMOTECC_DIR" ]]; then
        fail "RemoteCC 디렉토리가 없습니다: $REMOTECC_DIR"
        return
    fi

    # install-stable.sh가 있으면 사용 (빌드 + 릴리즈 배포 한번에)
    if [[ -f "$REMOTECC_DIR/scripts/install-stable.sh" ]]; then
        info "install-stable.sh 사용하여 빌드 및 배포..."
        if ! $DRY_RUN; then
            pushd "$REMOTECC_DIR" > /dev/null
            bash scripts/install-stable.sh
            popd > /dev/null
        else
            echo -e "${DIM}  [DRY-RUN] cd $REMOTECC_DIR && bash scripts/install-stable.sh${NC}"
        fi
        success "RemoteCC 빌드 및 안정 릴리즈 배포 완료"
    else
        info "cargo build --release 실행..."
        if ! $DRY_RUN; then
            pushd "$REMOTECC_DIR" > /dev/null
            cargo build --release
            if [[ ! -f "target/release/remotecc" ]]; then
                fail "cargo build 성공했지만 바이너리가 없습니다: target/release/remotecc"
                popd > /dev/null
                return
            fi
            # 수동 바이너리 배치
            mkdir -p "$REMOTECC_CONFIG_DIR/bin"
            cp target/release/remotecc "$REMOTECC_CONFIG_DIR/bin/remotecc"
            chmod +x "$REMOTECC_CONFIG_DIR/bin/remotecc"
            popd > /dev/null
        else
            echo -e "${DIM}  [DRY-RUN] cd $REMOTECC_DIR && cargo build --release${NC}"
        fi
        success "RemoteCC 빌드 완료"
    fi

    # --- PCD 빌드 ---
    divider
    info "PixelClawDashboard 빌드"
    if [[ ! -d "$PCD_DIR" ]]; then
        fail "PCD 디렉토리가 없습니다: $PCD_DIR"
        return
    fi

    # deploy-stable-release.sh가 있으면 사용 (빌드 + 스모크 테스트 + 릴리즈)
    if [[ -f "$PCD_DIR/scripts/runtime/deploy-stable-release.sh" ]]; then
        info "deploy-stable-release.sh 사용하여 빌드 및 배포..."
        if ! $DRY_RUN; then
            pushd "$PCD_DIR" > /dev/null
            pnpm install
            bash scripts/runtime/deploy-stable-release.sh
            popd > /dev/null
        else
            echo -e "${DIM}  [DRY-RUN] cd $PCD_DIR && pnpm install && bash scripts/runtime/deploy-stable-release.sh${NC}"
        fi
        success "PCD 빌드 및 안정 릴리즈 배포 완료"
    else
        info "pnpm install && pnpm build 실행..."
        if ! $DRY_RUN; then
            pushd "$PCD_DIR" > /dev/null
            pnpm install
            pnpm build
            popd > /dev/null
            # deploy 스크립트 없이 빌드한 경우 current symlink 생성
            if [[ ! -e "$PCD_SHARE_DIR/current" ]]; then
                mkdir -p "$PCD_SHARE_DIR"
                ln -sfn "$PCD_DIR" "$PCD_SHARE_DIR/current"
                info "PCD current symlink 생성: $PCD_SHARE_DIR/current → $PCD_DIR"
            fi
        else
            echo -e "${DIM}  [DRY-RUN] cd $PCD_DIR && pnpm install && pnpm build${NC}"
        fi
        success "PCD 빌드 완료"
    fi
}

# =============================================================================
# Phase 6: 디렉토리 구조 생성
# =============================================================================
phase_6_directory_structure() {
    header "Phase 6: 디렉토리 구조 생성"

    local dirs=(
        # RemoteCC 런타임
        "$REMOTECC_CONFIG_DIR"
        "$REMOTECC_CONFIG_DIR/bin"
        "$REMOTECC_CONFIG_DIR/runtime"
        "$REMOTECC_CONFIG_DIR/runtime/discord_uploads"
        "$REMOTECC_CONFIG_DIR/role-context"
        "$REMOTECC_CONFIG_DIR/shared_agent_memory"
        "$REMOTECC_CONFIG_DIR/releases"
        "$REMOTECC_CONFIG_DIR/themes"
        "$REMOTECC_CONFIG_DIR/workspace"
        "$REMOTECC_CONFIG_DIR/ai_sessions"
        "$REMOTECC_CONFIG_DIR/meetings"

        # PCD 런타임
        "$PCD_SHARE_DIR"
        "$PCD_SHARE_DIR/releases"
        "$PCD_STATE_DIR/prod"
        "$PCD_STATE_DIR/preview"
        "$PCD_STATE_DIR/logs"
        "$PCD_STATE_DIR/dispatch/handoff"

        # Claude Code
        "$HOME/.claude"
        "$CLAUDE_COMMANDS_DIR"

        # 기타
        "$HOME/.local/bin"
    )

    # OS별 서비스 디렉토리 추가
    if $IS_MACOS && [[ -n "$LAUNCH_AGENTS_DIR" ]]; then
        dirs+=("$LAUNCH_AGENTS_DIR")
    elif $IS_LINUX && [[ -n "$SYSTEMD_USER_DIR" ]]; then
        dirs+=("$SYSTEMD_USER_DIR")
    fi

    local created=0
    local existed=0
    for dir in "${dirs[@]}"; do
        if [[ -d "$dir" ]]; then
            ((existed++))
        else
            run mkdir -p "$dir"
            ((created++))
        fi
    done

    success "디렉토리 구조 확인 완료 (생성: $created, 기존: $existed)"
}

# =============================================================================
# Phase 7: Skills 설정
# =============================================================================
phase_7_skills_setup() {
    header "Phase 7: Skills 시스템 설정"

    # Claude commands 디렉토리 확인
    run mkdir -p "$CLAUDE_COMMANDS_DIR"

    if [[ -d "$SKILLS_DIR" ]]; then
        success "Skills 디렉토리 발견: $SKILLS_DIR"

        # skill-sync 스크립트 확인
        local sync_script="$SKILLS_DIR/skill-sync/scripts/sync_skills.py"
        if [[ -f "$sync_script" ]]; then
            info "skill-sync 실행 중..."
            if ! $DRY_RUN; then
                python3 "$sync_script" \
                    --central "$SKILLS_DIR" \
                    --verbose
            else
                echo -e "${DIM}  [DRY-RUN] python3 $sync_script --central $SKILLS_DIR --verbose${NC}"
            fi
            success "Skills 동기화 완료"
        else
            warn "skill-sync 스크립트 없음: $sync_script"
            info "수동으로 스킬 심링크를 생성합니다..."

            # manifest.json이 있으면 참조, 없으면 자동 탐색
            if ! $DRY_RUN; then
                for skill_dir in "$SKILLS_DIR"/*/; do
                    local skill_name
                    skill_name="$(basename "$skill_dir")"

                    # _shared, manifest.json 등 스킵
                    [[ "$skill_name" == _* ]] && continue
                    [[ ! -f "$skill_dir/SKILL.md" ]] && continue

                    local link_target="$CLAUDE_COMMANDS_DIR/$skill_name.md"
                    local link_source="$skill_dir/SKILL.md"

                    if [[ -L "$link_target" ]]; then
                        local current_target
                        current_target="$(readlink "$link_target")"
                        if [[ "$current_target" == "$link_source" ]]; then
                            continue  # 이미 올바른 심링크
                        fi
                        rm -f "$link_target"
                    elif [[ -f "$link_target" ]]; then
                        continue  # 실제 파일은 덮어쓰지 않음
                    fi

                    ln -s "$link_source" "$link_target"
                done
            fi
            success "스킬 심링크 생성 완료"
        fi
    else
        warn "스킬 디렉토리를 찾을 수 없습니다"
        echo ""
        echo -e "  ${DIM}이 스크립트를 rcc-pcd-bootstrap 디렉토리 안에서 실행하세요:${NC}"
        echo -e "  ${DIM}  cd rcc-pcd-bootstrap && bash setup.sh${NC}"
        echo ""
    fi
}

# =============================================================================
# Phase 8: LaunchAgent 등록
# =============================================================================
phase_8_services() {
    header "Phase 8: 서비스 등록"

    if $IS_MACOS; then
        _phase_8_launchd
    elif $IS_LINUX; then
        _phase_8_systemd
    fi
}

# --- macOS: LaunchAgent ---
_phase_8_launchd() {
    local username
    username="$(whoami)"
    local uid
    uid="$(id -u)"

    # --- RCC dcserver plist ---
    divider
    local rcc_label="com.${username}.remotecc.dcserver"
    local rcc_plist="$LAUNCH_AGENTS_DIR/${rcc_label}.plist"

    info "RCC dcserver LaunchAgent 설정"
    if [[ -f "$rcc_plist" ]]; then
        info "기존 plist 발견: $rcc_plist"
        if ! confirm "  RCC plist를 다시 생성할까요?" "n"; then
            skip "RCC plist 건너뜀"
        else
            _generate_rcc_plist "$rcc_label" "$rcc_plist"
        fi
    else
        _generate_rcc_plist "$rcc_label" "$rcc_plist"
    fi

    # launchd 로드
    if [[ -f "$rcc_plist" ]] && ! $DRY_RUN; then
        if launchctl print "gui/$uid/$rcc_label" >/dev/null 2>&1; then
            info "기존 RCC 서비스 재시작..."
            if launchctl kickstart -k "gui/$uid/$rcc_label"; then
                success "RCC dcserver LaunchAgent 재시작됨"
            else
                warn "RCC LaunchAgent kickstart 실패. 수동 확인 필요: launchctl print gui/$uid/$rcc_label"
            fi
        else
            info "RCC 서비스 로드..."
            if launchctl bootstrap "gui/$uid" "$rcc_plist"; then
                success "RCC dcserver LaunchAgent 활성화"
            else
                warn "RCC LaunchAgent bootstrap 실패. plist 확인: $rcc_plist"
            fi
        fi
    fi

    # --- PCD plist ---
    divider
    local pcd_label="com.pixelclaw.dashboard"
    local pcd_plist="$LAUNCH_AGENTS_DIR/${pcd_label}.plist"

    info "PCD LaunchAgent 설정"

    local pcd_session_token=""
    pcd_session_token="$(_get_pcd_session_token)"

    if [[ -f "$pcd_plist" ]]; then
        info "기존 plist 발견: $pcd_plist"
        if ! confirm "  PCD plist를 다시 생성할까요?" "n"; then
            skip "PCD plist 건너뜀"
        else
            _generate_pcd_plist "$pcd_label" "$pcd_plist" "$pcd_session_token"
        fi
    else
        _generate_pcd_plist "$pcd_label" "$pcd_plist" "$pcd_session_token"
    fi

    # launchd 로드
    if [[ -f "$pcd_plist" ]] && ! $DRY_RUN; then
        if launchctl print "gui/$uid/$pcd_label" >/dev/null 2>&1; then
            info "기존 PCD 서비스 재시작..."
            if launchctl kickstart -k "gui/$uid/$pcd_label"; then
                success "PCD LaunchAgent 재시작됨"
            else
                warn "PCD LaunchAgent kickstart 실패. 수동 확인 필요: launchctl print gui/$uid/$pcd_label"
            fi
        else
            info "PCD 서비스 로드..."
            if launchctl bootstrap "gui/$uid" "$pcd_plist"; then
                success "PCD LaunchAgent 활성화"
            else
                warn "PCD LaunchAgent bootstrap 실패. plist 확인: $pcd_plist"
            fi
        fi
    fi
}

# --- Linux/WSL2: systemd user units ---
_phase_8_systemd() {
    # systemd 사용 가능 여부 확인
    if ! systemctl --user status >/dev/null 2>&1; then
        fail "systemd가 활성화되지 않았습니다. Phase 1의 안내를 참고하세요."
        return
    fi

    local rcc_unit="remotecc-dcserver.service"
    local pcd_unit="pixelclaw-dashboard.service"

    # --- RCC systemd unit ---
    divider
    local rcc_unit_path="$SYSTEMD_USER_DIR/$rcc_unit"
    info "RCC dcserver systemd unit 설정"

    if [[ -f "$rcc_unit_path" ]]; then
        info "기존 unit 발견: $rcc_unit_path"
        if ! confirm "  RCC unit을 다시 생성할까요?" "n"; then
            skip "RCC unit 건너뜀"
        else
            _generate_rcc_systemd "$rcc_unit_path"
        fi
    else
        _generate_rcc_systemd "$rcc_unit_path"
    fi

    if [[ -f "$rcc_unit_path" ]] && ! $DRY_RUN; then
        systemctl --user daemon-reload
        systemctl --user enable "$rcc_unit"
        systemctl --user restart "$rcc_unit"
        success "RCC dcserver systemd unit 활성화"
    fi

    # --- PCD systemd unit ---
    divider
    local pcd_unit_path="$SYSTEMD_USER_DIR/$pcd_unit"
    info "PCD systemd unit 설정"

    local pcd_session_token=""
    pcd_session_token="$(_get_pcd_session_token)"

    if [[ -f "$pcd_unit_path" ]]; then
        info "기존 unit 발견: $pcd_unit_path"
        if ! confirm "  PCD unit을 다시 생성할까요?" "n"; then
            skip "PCD unit 건너뜀"
        else
            _generate_pcd_systemd "$pcd_unit_path" "$pcd_session_token"
        fi
    else
        _generate_pcd_systemd "$pcd_unit_path" "$pcd_session_token"
    fi

    if [[ -f "$pcd_unit_path" ]] && ! $DRY_RUN; then
        systemctl --user daemon-reload
        systemctl --user enable "$pcd_unit"
        systemctl --user restart "$pcd_unit"
        success "PCD systemd unit 활성화"
    fi

    # lingering 활성화 (로그아웃 후에도 서비스 유지)
    if ! $DRY_RUN; then
        loginctl enable-linger "$(whoami)" 2>/dev/null || true
        info "loginctl enable-linger 설정됨 (로그아웃 후에도 서비스 유지)"
    fi
}

# PCD SESSION_AUTH_TOKEN 읽기/생성 헬퍼
_get_pcd_session_token() {
    local token=""
    if [[ -f "$PCD_DIR/.env" ]]; then
        token="$(grep '^SESSION_AUTH_TOKEN=' "$PCD_DIR/.env" 2>/dev/null | cut -d= -f2 || true)"
    fi
    if [[ -z "$token" ]]; then
        token="$(openssl rand -base64 32)"
        warn "SESSION_AUTH_TOKEN이 없어 자동 생성됨"
    fi
    echo "$token"
}

# RCC plist 생성 헬퍼
_generate_rcc_plist() {
    local label="$1"
    local plist_path="$2"

    if $DRY_RUN; then
        echo -e "${DIM}  [DRY-RUN] $plist_path 생성${NC}"
        return
    fi

    cat > "$plist_path" << PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$HOME/.remotecc/bin/remotecc</string>
    <string>--dcserver</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>5</integer>
  <key>WorkingDirectory</key>
  <string>$HOME</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$HOMEBREW_PREFIX/bin:/usr/local/bin:/usr/bin:/bin:$HOME/.cargo/bin</string>
    <key>HOME</key>
    <string>$HOME</string>
  </dict>
  <key>StandardOutPath</key>
  <string>$HOME/.remotecc/dcserver.stdout.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/.remotecc/dcserver.stderr.log</string>
</dict>
</plist>
PLISTEOF

    success "RCC plist 생성: $plist_path"
}

# PCD plist 생성 헬퍼
_generate_pcd_plist() {
    local label="$1"
    local plist_path="$2"
    local session_token="$3"

    if $DRY_RUN; then
        echo -e "${DIM}  [DRY-RUN] $plist_path 생성${NC}"
        return
    fi

    # node 경로 감지
    local node_path
    node_path="$(which node 2>/dev/null || echo "$HOMEBREW_PREFIX/bin/node")"

    cat > "$plist_path" << PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$node_path</string>
    <string>--import</string>
    <string>tsx</string>
    <string>server/server-main.ts</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>5</integer>
  <key>WorkingDirectory</key>
  <string>$HOME/.local/share/pixel-claw-dashboard/current</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$HOMEBREW_PREFIX/bin:/usr/local/bin:/usr/bin:/bin</string>
    <key>NODE_PATH</key>
    <string>$HOME/.local/share/pixel-claw-dashboard/current/node_modules</string>
    <key>PORT</key>
    <string>8791</string>
    <key>HOST</key>
    <string>0.0.0.0</string>
    <key>SESSION_AUTH_TOKEN</key>
    <string>$session_token</string>
    <key>DB_PATH</key>
    <string>$HOME/.local/state/pixel-claw-dashboard/prod/pixel-claw-dashboard.sqlite</string>
  </dict>
  <key>StandardOutPath</key>
  <string>$HOME/.local/state/pixel-claw-dashboard/logs/prod.out.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/.local/state/pixel-claw-dashboard/logs/prod.err.log</string>
</dict>
</plist>
PLISTEOF

    success "PCD plist 생성: $plist_path"
}

# RCC systemd unit 생성 헬퍼
_generate_rcc_systemd() {
    local unit_path="$1"

    if $DRY_RUN; then
        echo -e "${DIM}  [DRY-RUN] $unit_path 생성${NC}"
        return
    fi

    mkdir -p "$(dirname "$unit_path")"
    cat > "$unit_path" << UNITEOF
[Unit]
Description=RemoteCC Discord Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$HOME/.remotecc/bin/remotecc --dcserver
WorkingDirectory=$HOME
Restart=always
RestartSec=5
Environment=PATH=/usr/local/bin:/usr/bin:/bin:$HOME/.cargo/bin
Environment=HOME=$HOME

StandardOutput=append:$HOME/.remotecc/dcserver.stdout.log
StandardError=append:$HOME/.remotecc/dcserver.stderr.log

[Install]
WantedBy=default.target
UNITEOF

    success "RCC systemd unit 생성: $unit_path"
}

# PCD systemd unit 생성 헬퍼
_generate_pcd_systemd() {
    local unit_path="$1"
    local session_token="$2"

    if $DRY_RUN; then
        echo -e "${DIM}  [DRY-RUN] $unit_path 생성${NC}"
        return
    fi

    local node_path
    node_path="$(which node 2>/dev/null || echo "/usr/bin/node")"

    mkdir -p "$(dirname "$unit_path")"
    cat > "$unit_path" << UNITEOF
[Unit]
Description=PixelClaw Dashboard
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$node_path --import tsx server/server-main.ts
WorkingDirectory=$HOME/.local/share/pixel-claw-dashboard/current
Restart=always
RestartSec=5
Environment=PATH=/usr/local/bin:/usr/bin:/bin
Environment=NODE_PATH=$HOME/.local/share/pixel-claw-dashboard/current/node_modules
Environment=PORT=8791
Environment=HOST=0.0.0.0
Environment=SESSION_AUTH_TOKEN=$session_token
Environment=DB_PATH=$HOME/.local/state/pixel-claw-dashboard/prod/pixel-claw-dashboard.sqlite

StandardOutput=append:$HOME/.local/state/pixel-claw-dashboard/logs/prod.out.log
StandardError=append:$HOME/.local/state/pixel-claw-dashboard/logs/prod.err.log

[Install]
WantedBy=default.target
UNITEOF

    success "PCD systemd unit 생성: $unit_path"
}

# =============================================================================
# Phase 9: 검증
# =============================================================================
phase_9_verification() {
    header "Phase 9: 설치 검증"

    local uid
    uid="$(id -u)"
    local username
    username="$(whoami)"

    if $DRY_RUN; then
        info "[DRY-RUN] 검증을 건너뜁니다"
        return
    fi

    # --- RCC 바이너리 확인 ---
    divider
    info "RCC 바이너리 확인"
    local rcc_bin="$REMOTECC_CONFIG_DIR/bin/remotecc"
    if [[ -x "$rcc_bin" ]]; then
        local rcc_version
        rcc_version="$("$rcc_bin" --version 2>/dev/null || echo '확인 불가')"
        success "RCC 바이너리 정상: $rcc_version"
    elif [[ -L "$rcc_bin" ]]; then
        # 심링크인 경우 대상 확인
        local link_target
        link_target="$(readlink -f "$rcc_bin" 2>/dev/null || echo '?')"
        if [[ -x "$link_target" ]]; then
            local rcc_version
            rcc_version="$("$rcc_bin" --version 2>/dev/null || echo '확인 불가')"
            success "RCC 바이너리 정상 (심링크): $rcc_version"
        else
            fail "RCC 바이너리 심링크 대상 없음: $link_target"
        fi
    else
        fail "RCC 바이너리 없음: $rcc_bin"
    fi

    # --- PCD 헬스체크 ---
    divider
    info "PCD 서버 헬스체크"
    local pcd_healthy=false
    # 최대 10초 대기
    for i in {1..10}; do
        if curl -fsS "http://localhost:8791/health" >/dev/null 2>&1; then
            pcd_healthy=true
            break
        fi
        sleep 1
    done
    if $pcd_healthy; then
        success "PCD 서버 정상 (localhost:8791/health)"
    else
        warn "PCD 서버 응답 없음 (아직 시작 중이거나 설정 필요)"
    fi

    # --- 서비스 상태 ---
    divider
    info "서비스 상태 확인"

    if $IS_MACOS; then
        local rcc_label="com.${username}.remotecc.dcserver"
        if launchctl print "gui/$uid/$rcc_label" >/dev/null 2>&1; then
            success "RCC dcserver LaunchAgent 로드됨"
        else
            warn "RCC dcserver LaunchAgent 로드 안 됨"
        fi

        local pcd_label="com.pixelclaw.dashboard"
        if launchctl print "gui/$uid/$pcd_label" >/dev/null 2>&1; then
            success "PCD LaunchAgent 로드됨"
        else
            warn "PCD LaunchAgent 로드 안 됨"
        fi
    elif $IS_LINUX; then
        if systemctl --user is-active remotecc-dcserver.service >/dev/null 2>&1; then
            success "RCC dcserver systemd unit 활성 (active)"
        else
            warn "RCC dcserver systemd unit 비활성"
        fi

        if systemctl --user is-active pixelclaw-dashboard.service >/dev/null 2>&1; then
            success "PCD systemd unit 활성 (active)"
        else
            warn "PCD systemd unit 비활성"
        fi
    fi

    # --- Skills 확인 ---
    divider
    info "Skills 심링크 확인"
    local skill_count=0
    local broken_count=0
    if [[ -d "$CLAUDE_COMMANDS_DIR" ]]; then
        for link in "$CLAUDE_COMMANDS_DIR"/*.md; do
            [[ -e "$link" ]] || continue
            ((skill_count++))
            if [[ -L "$link" ]] && [[ ! -e "$link" ]]; then
                ((broken_count++))
            fi
        done
    fi
    if (( skill_count > 0 )); then
        success "Claude Code 스킬: ${skill_count}개 등록됨"
        if (( broken_count > 0 )); then
            warn "깨진 심링크: ${broken_count}개 (Obsidian Sync 미완료?)"
        fi
    else
        warn "등록된 스킬 없음"
    fi

    # --- 핵심 설정 파일 ---
    divider
    info "설정 파일 확인"
    local config_files=(
        "$REMOTECC_CONFIG_DIR/bot_settings.json:RCC bot_settings.json"
        "$PCD_DIR/.env:PCD .env"
    )
    for entry in "${config_files[@]}"; do
        local path="${entry%%:*}"
        local name="${entry##*:}"
        if [[ -f "$path" ]]; then
            success "$name 존재"
        else
            warn "$name 없음: $path"
        fi
    done
}

# =============================================================================
# 최종 요약
# =============================================================================
print_summary() {
    header "설치 완료 요약"

    local username
    username="$(whoami)"

    echo ""
    echo -e "  ${BOLD}결과:${NC}"
    echo -e "    ${GREEN}성공: $PASS_COUNT${NC}  ${YELLOW}경고: $WARN_COUNT${NC}  ${RED}실패: $FAIL_COUNT${NC}  ${DIM}건너뜀: $SKIP_COUNT${NC}"
    echo ""

    echo -e "  ${BOLD}주요 경로:${NC}"
    echo -e "    RemoteCC 소스    : $REMOTECC_DIR"
    echo -e "    RemoteCC 설정    : $REMOTECC_CONFIG_DIR/"
    echo -e "    RemoteCC 바이너리: $REMOTECC_CONFIG_DIR/bin/remotecc"
    echo -e "    PCD 소스         : $PCD_DIR"
    echo -e "    PCD 런타임       : $PCD_SHARE_DIR/current"
    echo -e "    PCD DB           : $PCD_STATE_DIR/prod/"
    echo -e "    PCD 로그         : $PCD_STATE_DIR/logs/"
    echo -e "    Skills 원본      : $SKILLS_DIR"
    echo -e "    Claude 명령어    : $CLAUDE_COMMANDS_DIR/"
    echo ""

    echo -e "  ${BOLD}서비스:${NC}"
    if $IS_MACOS; then
        echo -e "    RCC: com.${username}.remotecc.dcserver (LaunchAgent)"
        echo -e "    PCD: com.pixelclaw.dashboard (LaunchAgent)"
    else
        echo -e "    RCC: remotecc-dcserver.service (systemd user)"
        echo -e "    PCD: pixelclaw-dashboard.service (systemd user)"
    fi
    echo ""

    echo -e "  ${BOLD}유용한 명령어:${NC}"
    if $IS_MACOS; then
        echo -e "    ${DIM}# RCC dcserver 재시작${NC}"
        echo -e "    launchctl kickstart -k gui/\$(id -u)/com.${username}.remotecc.dcserver"
        echo ""
        echo -e "    ${DIM}# PCD 재시작${NC}"
        echo -e "    launchctl kickstart -k gui/\$(id -u)/com.pixelclaw.dashboard"
    else
        echo -e "    ${DIM}# RCC dcserver 재시작${NC}"
        echo -e "    systemctl --user restart remotecc-dcserver"
        echo ""
        echo -e "    ${DIM}# PCD 재시작${NC}"
        echo -e "    systemctl --user restart pixelclaw-dashboard"
    fi
    echo ""
    echo -e "    ${DIM}# RCC 로그 확인${NC}"
    echo -e "    tail -f ~/.remotecc/dcserver.stdout.log"
    echo ""
    echo -e "    ${DIM}# PCD 로그 확인${NC}"
    echo -e "    tail -f ~/.local/state/pixel-claw-dashboard/logs/prod.out.log"
    echo ""
    echo -e "    ${DIM}# 스킬 동기화${NC}"
    echo -e "    python3 $SKILLS_DIR/skill-sync/scripts/sync_skills.py --central $SKILLS_DIR --verbose"
    echo ""

    if (( FAIL_COUNT > 0 )); then
        echo -e "  ${RED}${BOLD}주의: $FAIL_COUNT 개 항목이 실패했습니다. 위 로그를 확인하세요.${NC}"
    elif (( WARN_COUNT > 0 )); then
        echo -e "  ${YELLOW}${BOLD}$WARN_COUNT 개 경고가 있습니다. 필요시 수동으로 처리하세요.${NC}"
    else
        echo -e "  ${GREEN}${BOLD}모든 설정이 정상적으로 완료되었습니다!${NC}"
    fi
    echo ""
}

# =============================================================================
# 메인 실행
# =============================================================================
main() {
    parse_args "$@"

    echo ""
    echo -e "${BOLD}${CYAN}╔═══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${CYAN}║   RCC + PCD + Skills 인프라 부트스트랩 설치 v${SCRIPT_VERSION}          ║${NC}"
    echo -e "${BOLD}${CYAN}║                                                               ║${NC}"
    local os_display="$OS_TYPE"
    $IS_WSL && os_display="Linux (WSL2)"
    echo -e "${BOLD}${CYAN}║   OS:       $(printf '%-46s' "$os_display")║${NC}"
    echo -e "${BOLD}${CYAN}║   아키텍처: $(printf '%-46s' "$ARCH")║${NC}"
    local pkg_mgr="apt"
    $IS_MACOS && pkg_mgr="Homebrew ($HOMEBREW_PREFIX)"
    echo -e "${BOLD}${CYAN}║   패키지:   $(printf '%-46s' "$pkg_mgr")║${NC}"
    echo -e "${BOLD}${CYAN}╚═══════════════════════════════════════════════════════════════╝${NC}"
    echo ""

    if ! confirm "전체 설치를 시작할까요?"; then
        echo "취소되었습니다."
        exit 0
    fi

    # Phase 6 (디렉토리)을 먼저 실행 — 다른 Phase들이 디렉토리에 의존
    phase_6_directory_structure
    phase_1_prerequisites
    phase_2_cli_tools
    phase_3_discord_setup
    phase_4_clone_repos
    phase_5_build_install
    phase_7_skills_setup
    phase_8_services
    phase_9_verification

    print_summary
}

main "$@"
