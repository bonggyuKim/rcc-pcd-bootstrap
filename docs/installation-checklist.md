# 설치 체크리스트 (수동 작업)

> 부트스트랩 스크립트 실행 전/중/후에 사람이 직접 해야 하는 작업 목록
> 관련 문서: [Distribution Guide](distribution-guide.md)

---

## Phase 0: WSL2 사전 설정 (Windows만 해당)

- [ ] WSL2 설치: PowerShell(관리자)에서 `wsl --install`
- [ ] Ubuntu 배포판 설치: `wsl --install -d Ubuntu-24.04`
- [ ] WSL2에서 systemd 활성화:
```bash
grep -q 'systemd=true' /etc/wsl.conf 2>/dev/null || \
  echo -e '[boot]\nsystemd=true' | sudo tee -a /etc/wsl.conf
```
- [ ] PowerShell에서 WSL 재시작: `wsl --shutdown` 후 다시 열기
- [ ] systemd 동작 확인: `systemctl --user status`

> 이후 모든 작업은 WSL2 터미널 안에서 진행합니다.

---

## Phase A: 스크립트 실행 전 (사전 준비)

### A1. Discord 봇 생성
- [ ] [Discord Developer Portal](https://discord.com/developers/applications) 접속
- [ ] **Claude 세션용 봇** 생성 (필수)
  - New Application > 이름 입력 > Bot 탭 > Reset Token > 토큰 복사
  - Privileged Gateway Intents: **Message Content Intent** 활성화
  - OAuth2 > URL Generator > `bot` + `applications.commands` 선택
  - Bot Permissions: `Administrator` 선택
  - 생성된 URL로 Discord 서버에 봇 초대
- [ ] **Codex 세션용 봇** 생성 (선택, 위와 동일 절차)
- [ ] **PCD Announce 봇** 생성 (선택, 위와 동일 절차)

### A2. Discord 서버 준비
- [ ] Discord 서버 생성 (또는 기존 서버 사용)
- [ ] 채널 구조 생성 (예시):
  - `#mac-mini` — 메인 제어 채널
  - 에이전트 채널 필요 시 추가 (`#pmd-cc`, `#td-cc` 등)
- [ ] 자신의 **Discord User ID** 확인
  - 사용자 설정 > 고급 > 개발자 모드 활성화
  - 자기 프로필 우클릭 > "사용자 ID 복사"

### A3. API 키 준비
- [ ] **Anthropic API Key** 발급 — [Anthropic Console](https://console.anthropic.com/)
- [ ] **OpenAI API Key** 발급 (선택, Codex 사용 시) — [OpenAI Platform](https://platform.openai.com/)

### A4. GitHub 접근 권한
- [ ] `gh auth login` 또는 SSH 키 설정 완료
- [ ] RemoteCC, PCD 저장소 접근 가능 확인

### A5. Obsidian (선택)
- [ ] Obsidian 앱 설치
- [ ] Obsidian Sync 구독 및 볼트 동기화 설정
- [ ] 또는 git clone으로 볼트 수동 복사

---

## Phase B: 스크립트 실행 중 (인터랙티브 입력)

스크립트가 아래 항목을 순서대로 물어봅니다. 미리 준비해두면 빠르게 진행됩니다.

### B1. 설치 시작 확인
- [ ] "전체 설치를 시작할까요?" — `Y` 입력

### B2. 선택 패키지
- [ ] `gog` (Google Calendar CLI) 설치 여부 — Y/n
- [ ] `remindctl` (Apple Reminders CLI) 설치 여부 — Y/n

### B3. AI CLI
- [ ] Codex CLI 설치 여부 — Y/n

### B4. Discord 토큰 입력
- [ ] **Claude 봇 토큰** 붙여넣기 (필수)
- [ ] **Codex 봇 토큰** 붙여넣기 (선택, Enter로 건너뛰기)
- [ ] **PCD Announce 봇 토큰** 붙여넣기 (선택, Enter로 건너뛰기)
- [ ] **Owner Discord User ID** 입력 (필수)
- [ ] **추가 허용 User IDs** 입력 (쉼표 구분, Enter로 건너뛰기)
- [ ] **허용 Bot IDs** 입력 (쉼표 구분, Enter로 건너뛰기)

### B5. 재설치 시 추가 확인
- [ ] 기존 Discord 설정 덮어쓰기 여부 — Y/n
- [ ] 기존 RCC plist 재생성 여부 — Y/n
- [ ] 기존 PCD plist 재생성 여부 — Y/n

---

## Phase C: 스크립트 실행 후 (수동 후속 작업)

### C1. AI CLI 인증
- [ ] `claude login` — Claude Code 로그인
- [ ] `codex auth` — Codex CLI 인증 (설치한 경우)

### C2. role_map.json 기본 생성
- [ ] `~/.remotecc/role_map.json` 생성 (상세 설정은 C6 참조)
- [ ] 최소 예시:
```json
{
  "byChannelId": {
    "<YOUR_CHANNEL_ID>": {
      "roleId": "mac-mini",
      "promptFile": "~/.remotecc/role-context/mac-mini.md"
    }
  }
}
```
- [ ] 채널 ID 확인: Discord 개발자 모드에서 채널 우클릭 > "채널 ID 복사"

### C3. CLAUDE.md 커스터마이징
- [ ] `~/.claude/CLAUDE.md` 열기
- [ ] 자신의 워크플로우에 맞게 수정
  - 언어 설정, 작업 원칙, 보고 형식 등
  - 기본 템플릿은 스크립트가 생성하지 않으므로 기존 사용자 것을 참고

### C4. 방화벽 허용
- [ ] **macOS**: Node.js 등 네트워크 허용 팝업이 나타나면 "허용" 클릭
  - 반복 팝업이 문제되면: 시스템 설정 → 개인정보 및 보안 → 방화벽에서 해당 앱 허용
- [ ] **WSL2/Linux**: 별도 방화벽 설정 불필요 (Windows 방화벽이 WSL2 트래픽 허용)
  - 외부 접근 필요 시 Windows 방화벽에서 포트 8791 허용

### C5. 서비스 동작 확인

**macOS:**
- [ ] RCC 상태: `launchctl list | grep remotecc`
- [ ] PCD 상태: `launchctl list | grep pixelclaw`

**WSL2 / Linux:**
- [ ] RCC 상태: `systemctl --user status remotecc-dcserver`
- [ ] PCD 상태: `systemctl --user status pixelclaw-dashboard`

**공통:**
- [ ] RCC 로그: `tail -20 ~/.remotecc/dcserver.stderr.log`
- [ ] PCD 헬스체크: `curl localhost:8791/health`
- [ ] Discord에서 봇 온라인 확인 후 테스트 메시지 전송

### C6. role_map.json 상세 설정

`~/.remotecc/role_map.json`은 Discord 채널과 에이전트 역할을 연결합니다.

- [ ] 각 에이전트 채널의 **채널 ID** 확인 (개발자 모드 → 우클릭 → "채널 ID 복사")
- [ ] `byChannelId` 에 채널별 바인딩 추가:
```json
{
  "byChannelId": {
    "<channel-id>": {
      "roleId": "my-agent",
      "promptFile": "~/.remotecc/role-context/my-agent.md"
    }
  },
  "fallbackByChannelName": { "enabled": true },
  "byChannelName": {}
}
```
- [ ] 각 바인딩에 필요시 선택 필드 추가:
  - `"provider": "claude"` 또는 `"codex"` — 특정 AI로 강제
  - `"workspace": "~/my-project"` — 작업 디렉토리 지정
- [ ] 미팅 에이전트를 사용할 경우 `meeting` 섹션 추가 (선택)

### C7. 에이전트 role-context 파일 생성

`~/.remotecc/role-context/` 에 각 에이전트의 정체성 파일을 배치합니다.

- [ ] `mkdir -p ~/.remotecc/role-context/`
- [ ] 에이전트별 마크다운 프롬프트 파일 생성 (최대 12,000자):
```bash
cat > ~/.remotecc/role-context/my-agent.md << 'EOF'
You are the [Agent Name].
- [역할 설명]
- [행동 지침]
- [보고 형식]
EOF
```
- [ ] `role_map.json`의 `promptFile` 경로가 실제 파일과 일치하는지 확인
- [ ] Obsidian vault에서 관리하는 경우 심링크 사용 가능:
```bash
ln -s ~/my-vault/agents/my-agent.md ~/.remotecc/role-context/my-agent.md
```

### C8. shared_agent_memory (자동 관리)

에이전트 간 대화 기록은 `~/.remotecc/shared_agent_memory/` 에 자동 저장됩니다.

- [ ] 별도 설정 불필요 — 첫 대화 시 자동 생성
- [ ] 역할별 `{role_id}.json` 파일로 최근 40턴 유지
- [ ] Claude/Codex 교차 세션 경험이 자동 공유됨

### C9. Claude Code 글로벌 설정 (선택)

- [ ] `~/.claude/CLAUDE.md` 생성 또는 편집:
```bash
nano ~/.claude/CLAUDE.md
```
- [ ] 권장 설정 항목:
  - 선호 언어 (예: "한국어로 소통한다")
  - 작업 원칙 (자율 모드, 검증 필수 등)
  - 보고 형식 (변경 요약 → 파일 목록 → 검증 결과)
- [ ] 프로젝트별 설정은 해당 프로젝트에서 Claude Code가 자동 생성

---

## 소요 시간 예상

- **Phase A** (사전 준비): Discord 봇 생성이 대부분 — 봇당 5분
- **Phase B** (스크립트 실행): 토큰 붙여넣기 위주 — 빌드 제외 5분
- **Phase C** (후속 작업): role_map.json + 검증 — 10분

---

## 변경 이력

- 2026-03-11: 초안 작성
- 2026-03-11: WSL2/Linux Phase 0 및 서비스 관리 섹션 추가
- 2026-03-11: C6~C9 에이전트/메모리 설정 가이드 보강
