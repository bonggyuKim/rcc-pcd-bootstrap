---
name: local-agent-session
description: 현재 채널의 에이전트를 로컬 Ghostty 터미널에서 열어준다. "터미널에서 작업할래", "맥미니에서 로컬로 열어줘", "맥북 터미널에서 이어서", "로컬 세션 열어줘", "터미널에서 코덱스로 작업할래", "이전 대화 이어서 작업할래", "백그라운드로 돌려줘" 등의 요청에 트리거한다. 어느 에이전트 채널에서든 사용 가능하며, 자신의 roleId를 자동으로 인식한다.
---

에이전트의 로컬 터미널 세션을 Ghostty + tmux + bypass 모드로 연다.

## 트리거 예시
- "터미널에서 작업할래 장비는 맥미니"
- "맥북에서 터미널에서 이어서 작업할래"
- "로컬 세션 열어줘 맥미니"
- "맥북에서 로컬로 열어줘"
- "터미널에서 코덱스로 작업할래 맥미니"
- "맥북에서 클로드로 열어줘"
- "이전 대화 이어서 작업할래 맥미니"
- "맥북에서 디스코드 대화 이어가고 싶어"
- "맥미니에서 resume으로 열어줘"
- "맥미니에서 백그라운드로 돌려줘"
- "맥북에서 헤드리스로 실행해줘"
- "창 안 띄우고 맥미니에서 돌려줘"

## Provider 규칙
- **명시하지 않으면**: 현재 채널의 provider를 따른다 (claude 채널이면 claude, codex 채널이면 codex)
- **명시하면**: 해당 provider로 실행한다 (예: codex 채널에서 "클로드로 열어줘" → claude로 실행)
- claude: `claude --append-system-prompt` + `--dangerously-skip-permissions`
- codex: `codex --dangerously-bypass-approvals-and-sandbox "<IDENTITY prompt>"`

## 세션 모드 (4번째 인자)
- **기본값은 continue** — 해당 workspace의 가장 최근 대화를 자동으로 이어간다
- `pick`: "골라서", "피커", "pick" 등 여러 대화 중 선택하고 싶을 때. 대화 피커(picker) UI가 열린다
- `new`: "새로", "new", "처음부터" 등 명시적으로 새 세션을 요청할 때
- `headless`: "백그라운드", "헤드리스", "창 안 띄우고" 등. tmux + CLI만 실행하고 Ghostty 창은 열지 않는다. 채널명/채널ID를 함께 넘겼다면 `tmux attach -t local-{roleId}-{channel}` 형태로 나중에 직접 붙을 수 있다
- claude continue: `claude --continue --dangerously-skip-permissions`
- claude pick: `claude --resume --dangerously-skip-permissions`
- claude new: `claude --append-system-prompt` + `--dangerously-skip-permissions`
- codex continue: `codex --dangerously-bypass-approvals-and-sandbox`
- codex pick: `codex resume --dangerously-bypass-approvals-and-sandbox`
- codex new: `codex --dangerously-bypass-approvals-and-sandbox "<IDENTITY prompt>"`

## 실행
```bash
bash ~/ObsidianVault/RemoteVault/99_Skills/local-agent-session/scripts/open_local_agent.sh <roleId> <mac-mini|mac-book> [claude|codex] [new|pick|headless] [channelName|channelId]
```

- 3번째 인자 생략 시 기본값은 `claude`. 호출하는 에이전트가 자신의 provider를 알고 있으므로 적절히 넘겨야 한다.
- 4번째 인자 생략 시 기본값은 `continue` (최근 대화 자동 이어가기). `pick`이면 피커, `new`면 새 세션, `headless`면 tmux만.
- 5번째 인자는 선택사항이지만, `cc/cdx`처럼 같은 roleId를 공유하는 채널에서는 반드시 현재 채널명 또는 채널ID를 넘겨야 한다. 그래야 channel-specific `workspace`와 tmux 세션명이 분리된다.

## 동작
1. 현재 채널의 roleId를 자동 인식한다 (role prompt의 `## identity` 섹션에서)
2. `~/.remotecc/role_map.json`에서 현재 채널의 `workspace` 경로를 우선 조회한다. 채널 인자가 없으면 provider 기반으로 fallback한다.
3. 채널 인자가 있으면 `local-{roleId}-{channel}` 이름의 tmux 세션을 생성한다
4. 선택된 provider CLI를 bypass 모드로 실행한다 (continue=최근대화, pick=피커, new=새세션, headless=tmux만)
5. headless가 아니면 Ghostty 창이 열리며 해당 tmux 세션에 attach된다

## 주의사항
- **장비를 명시하지 않으면 반드시 사용자에게 물어봐야 한다** (알아서 결정 금지)
- 이미 같은 이름의 tmux 세션이 있으면 제거 후 새로 생성한다
- Discord의 에이전트와 동일한 IDENTITY.md + MEMORY.md를 공유하므로 기억이 이어진다
- continue/pick 모드에서는 IDENTITY.md가 주입되지 않는다 (이전 대화 컨텍스트에 이미 포함)
- 원격 머신(SSH)은 로그인 세션이 활성화되어 있어야 Ghostty가 열린다
