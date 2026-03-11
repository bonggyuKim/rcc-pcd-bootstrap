---
name: send-agent-message
description: "다른 에이전트 채널에 메시지를 전송한다. PCD 공지사항 봇을 통해 전송하므로 수신 에이전트가 응답한다. '에이전트에게 보내', 'DD한테 전달', 'TD에게 요청', '메시지 보내' 등의 맥락에서 사용. remotecc --discord-sendmessage는 사용하지 않는다 — 클로드봇/코덱스봇으로 전송되어 에이전트가 무시하기 때문."
---

# 에이전트 간 메시지 전송

PCD API의 `send-target` 엔드포인트를 사용하여 공지사항 봇으로 Discord 채널에 메시지를 보낸다.
클로드봇/코덱스봇이 아닌 공지사항 봇으로 전송되므로 수신 에이전트가 응답한다.

## 채널 ID 맵

PCD DB의 `agents` 테이블에서 채널 ID를 조회하거나, 아래 구조를 참고하여 환경별로 설정한다.

| 역할 | 채널명 | 채널 ID |
|------|--------|---------|
| ch-pmd (claude) | cookingheart-pm-cc | `<channel-id>` |
| ch-pd (claude) | cookingheart-pd-cc | `<channel-id>` |
| ch-dd (claude) | cookingheart-dd-cc | `<channel-id>` |
| ch-td (claude) | cookingheart-td-cc | `<channel-id>` |
| ch-tad (claude) | cookingheart-tad-cc | `<channel-id>` |
| ch-ad (claude) | cookingheart-ad-cc | `<channel-id>` |
| ch-qad (claude) | cookingheart-qad-cc | `<channel-id>` |
| ch-pmd (codex) | cookingheart-pm-cdx | `<channel-id>` |
| ch-pd (codex) | cookingheart-pd-cdx | `<channel-id>` |
| ch-dd (codex) | cookingheart-dd-cdx | `<channel-id>` |
| ch-td (codex) | cookingheart-td-cdx | `<channel-id>` |
| ch-tad (codex) | cookingheart-tad-cdx | `<channel-id>` |
| ch-ad (codex) | cookingheart-ad-cdx | `<channel-id>` |
| ch-qad (codex) | cookingheart-qad-cdx | `<channel-id>` |
| PCD (claude) | pixelclawdashboard-cc | `<channel-id>` |
| PCD (codex) | pixelclawdashboard-cdx | `<channel-id>` |
| RCC (claude) | remotecc-cc | `<channel-id>` |
| RCC (codex) | remotecc-cdx | `<channel-id>` |

> 채널 ID는 Discord 서버 설정에서 확인하거나 PCD DB를 조회하여 채운다.

## 전송 명령

```bash
curl -s -X POST http://127.0.0.1:8791/api/discord/send-target \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <SESSION_AUTH_TOKEN>" \
  -d '{"target":"channel:{CHANNEL_ID}","content":"{메시지 내용}","source":"{발신자 역할}"}'
```

## 콜백 (응답 후 후속 처리)

수신 에이전트의 답변을 받아서 업무를 이어서 처리해야 하는 경우, 메시지 끝에 콜백 정보를 포함한다.
수신 에이전트는 작업 완료 후 이 스킬을 사용하여 발신자 채널에 결과를 전달한다.

**콜백 포맷** — 메시지 끝에 다음을 추가:
```
---
📌 회신 요청: 작업 완료 후 send-agent-message 스킬로 {발신자 채널}에 결과를 전달해주세요.
회신 대상: channel:{발신자_CHANNEL_ID}
회신 시 접두어: [수신자 → 발신자]
호출 체인: {발신자} → {수신자} (depth: N)
```

**예시:**
```
---
📌 회신 요청: 작업 완료 후 send-agent-message 스킬로 PMD 채널에 결과를 전달해주세요.
회신 대상: channel:<PMD_CHANNEL_ID>
회신 시 접두어: [DD → PMD]
호출 체인: PMD → DD (depth: 1)
```

## 재귀 호출 방지

에이전트 간 메시지가 재귀적으로 무한 루프에 빠지는 것을 방지한다.

1. **depth 추적** — 메시지에 `호출 체인`과 `depth`를 기록한다
2. **depth 계산** — 콜백 수신 후 다시 다른 에이전트에게 보낼 때 depth를 +1 한다
3. **depth > 10 시 검증** — 호출 체인을 확인하여 동일 패턴이 반복되는지 검사한다
   - 동일 A→B→A→B 패턴이 3회 이상 반복되면 **무한 루프로 판정, 전송 중단**
   - 패턴이 다르면 (A→B→C→D 등 비순환) 계속 진행 허용
4. **무한 루프 판정 시** — 전송하지 않고, 현재 채널에 "무한 루프 감지: {호출 체인}" 경고 메시지를 출력한다

## 주의사항

1. **반드시 PCD API를 사용** — `remotecc --discord-sendmessage`로 보내면 클로드봇/코덱스봇으로 전송되어 수신 에이전트가 무시한다
2. **content 내 큰따옴표 이스케이프** — JSON 안이므로 `\"` 처리 필요
3. **줄바꿈은 `\n`** — JSON 문자열 안에서 줄바꿈은 `\n`으로
4. **source 필드** — 발신자 역할 ID를 넣는다 (예: `ch-pmd`, `ch-td`)
5. **메시지 접두어 권장** — `[PMD → DD]` 형식으로 발신/수신 역할을 명시하면 맥락 파악이 쉽다
6. **Discord 메시지 길이 제한** — 2000자 초과 시 분할 전송 필요

## 사용 예시

### 단순 전달 (회신 불필요):
```bash
curl -s -X POST http://127.0.0.1:8791/api/discord/send-target \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <SESSION_AUTH_TOKEN>" \
  -d '{"target":"channel:<DD_CHANNEL_ID>","content":"**[PMD → DD] 안내 사항**\n\n내용","source":"ch-pmd"}'
```

### 회신 필요 (콜백 포함):
```bash
curl -s -X POST http://127.0.0.1:8791/api/discord/send-target \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <SESSION_AUTH_TOKEN>" \
  -d '{"target":"channel:<TD_CHANNEL_ID>","content":"**[PMD → TD] 작업 요청**\n\n내용\n\n---\n📌 회신 요청: 작업 완료 후 send-agent-message 스킬로 PMD 채널에 결과를 전달해주세요.\n회신 대상: channel:<PMD_CHANNEL_ID>\n회신 시 접두어: [TD → PMD]\n호출 체인: PMD → TD (depth: 1)","source":"ch-pmd"}'
```
