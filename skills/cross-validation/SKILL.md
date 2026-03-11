---
name: cross-validation
description: Codex-Claude 교차검증 skill. 한쪽 모델이 세운 계획(plan)을 카운터 모델에게 비판적으로 검토시키고, 최대 3라운드 공방을 거쳐 구조화된 교차검증 보고서를 생성한다. "교차검증 해줘", "계획 검증", "cross-validate" 요청 시 사용.
---

# Cross-Validation Skill

두 AI 모델(Codex/Claude)을 적대적 리뷰어-방어자 쌍으로 배치하여
계획/설계 문서를 교차검증한다.

## 사전 조건

- `codex` CLI + `claude` CLI 설치 필요 (mac-mini, mac-book 모두 가능)
- 검증할 plan 파일이 존재해야 함

## 사용법

```bash
python3 <skill_dir>/scripts/cross_validate.py \
  --plan <plan_file.md> \
  --origin <codex|claude> \
  --max-rounds 3 \
  --output-dir ~/ObsidianVault/RemoteVault/80_검증/교차검증
```

### 필수 인자

| 인자 | 설명 |
|------|------|
| `--plan` | 검증할 계획 파일 경로 (.md) |
| `--origin` | 계획을 세운 모델 (`codex` 또는 `claude`) |

### 선택 인자

| 인자 | 기본값 | 설명 |
|------|--------|------|
| `--max-rounds` | 3 | 최대 공방 라운드 수 (1~3) |
| `--output-dir` | ~/ObsidianVault/RemoteVault/80_검증/교차검증 | 결과 저장 경로 |
| `--timeout` | 600 | 모델 호출 당 제한 시간(초) |

## 라운드 구조

```
Plan (Model A)
  └→ Round 1: Critique (Model B) → Defense (Model A)
  └→ Round 2: Critique (Model B) → Defense (Model A)
  └→ Round 3: Final Critique (Model B)
  └→ Synthesis (Model B): 수용/거부/미해결 정리
```

## 결과물

`{output-dir}/xv-{YYYYMMDD-HHmm}-{origin}.md` 형식의 마크다운 보고서.

## 제약

- 라운드 당 최대 600초 제한
- plan 파일은 200KB 이하 권장
- Codex 호출은 `codex exec` 모드 (비대화형)
- Claude 호출은 `claude --print` 모드 (비대화형)
