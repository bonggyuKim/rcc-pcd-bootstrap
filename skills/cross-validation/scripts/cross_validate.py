#!/usr/bin/env python3
"""Cross-validation orchestrator: adversarial Codex <-> Claude review rounds."""

import argparse
import datetime
import json
import os
import subprocess
import sys
import textwrap
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
SHARED_DIR = SCRIPT_DIR.parents[1] / "_shared"
if str(SHARED_DIR) not in sys.path:
    sys.path.insert(0, str(SHARED_DIR))

try:
    from vault_paths import resolve_vault_path
except Exception:  # pragma: no cover - local fallback for direct execution
    resolve_vault_path = None


def default_output_dir() -> str:
    fallback = Path.home() / "ObsidianVault" / "RemoteVault" / "80_검증" / "교차검증"
    if resolve_vault_path is None:
        return str(fallback)
    resolved = resolve_vault_path("cross_validation_root", start=SCRIPT_DIR, default=fallback)
    return str(resolved or fallback)

# ── Prompts ──────────────────────────────────────────────────────────────────

CRITIC_SYSTEM = textwrap.dedent("""\
    너는 시니어 시스템 아키텍트이며, 적대적 리뷰어 역할을 한다.
    아래 계획(또는 방어 응답)을 읽고, 다음을 집요하게 찾아라:
    - 구조적 결함
    - 위험한 가정
    - 과설계 또는 누락
    - 문서와 현실의 괴리
    - 구현 리스크와 의존성 충돌

    규칙:
    - 칭찬 금지. 문제점과 반론만 제시.
    - 가능하면 파일 경로, 설정값, 코드를 근거로 인용.
    - 각 지적에 심각도를 매겨라: [CRITICAL] [HIGH] [MEDIUM] [LOW]
    - 한국어로 답하라.
""")

DEFENDER_SYSTEM = textwrap.dedent("""\
    너는 아래 계획의 저자이며, 비판적 리뷰에 방어 응답을 한다.
    각 비판에 대해:
    1. 수용 - 타당하면 무엇을 어떻게 바꿀지 명시
    2. 거부 - 틀렸으면 근거를 들어 반박
    3. 부분 수용 - 뉘앙스를 명확히

    규칙:
    - 근거 없는 방어 금지. 비판이 맞으면 인정.
    - 응답 끝에 "수정된 액션 리스트"를 반드시 포함.
    - 한국어로 답하라.
""")

SYNTHESIS_SYSTEM = textwrap.dedent("""\
    너는 다라운드 적대적 리뷰의 최종 합성을 담당한다.
    전체 라운드 기록을 읽고 다음 섹션으로 정리하라:

    ## 수용된 변경
    비판이 맞았고 저자가 수용한 항목.

    ## 거부된 비판
    저자가 근거를 들어 반박에 성공한 항목.

    ## 미해결 쟁점
    합의에 이르지 못한 항목. 사람의 판단이 필요.

    ## 수정된 계획 요약
    모든 수용된 변경을 반영한 최종 계획 골격.

    규칙:
    - 각 항목에 라운드 번호와 출처(비판/방어)를 명기.
    - 한국어로 답하라.
""")


# ── Model invocation ─────────────────────────────────────────────────────────

def invoke_codex(prompt, timeout):
    """Call Codex CLI in exec mode and return response text."""
    import tempfile

    with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as tmp:
        output_file = tmp.name

    cmd = [
        "codex", "exec",
        "--output-last-message", output_file,
        "--dangerously-bypass-approvals-and-sandbox",
        "--skip-git-repo-check",
        "--ephemeral",
    ]
    try:
        result = subprocess.run(
            cmd, input=prompt, capture_output=True, text=True, timeout=timeout + 60
        )
    except subprocess.TimeoutExpired:
        return "[ERROR] Codex timeout"
    finally:
        pass  # output_file cleaned up below

    if result.returncode != 0:
        return f"[ERROR] Codex failed (exit {result.returncode}):\n{result.stderr[:800]}"

    try:
        with open(output_file, "r") as f:
            text = f.read().strip()
        return text if text else result.stdout.strip()
    except FileNotFoundError:
        return result.stdout.strip()
    finally:
        try:
            os.unlink(output_file)
        except OSError:
            pass


def invoke_claude(prompt, timeout):
    """Call Claude Code CLI in --print mode and return response text."""
    try:
        result = subprocess.run(
            [
                "claude", "--print",
                "--allowedTools", "Read,Glob,Grep",
                "--dangerously-skip-permissions",
            ],
            input=prompt,
            capture_output=True,
            text=True,
            timeout=timeout + 60,
        )
    except subprocess.TimeoutExpired:
        return "[ERROR] Claude timeout"

    if result.returncode != 0:
        return f"[ERROR] Claude failed (exit {result.returncode}):\n{result.stderr[:800]}"

    return result.stdout.strip()


def invoke_model(model, prompt, timeout):
    """Dispatch to the correct model CLI."""
    if model == "codex":
        return invoke_codex(prompt, timeout)
    else:
        return invoke_claude(prompt, timeout)


# ── Prompt builders ──────────────────────────────────────────────────────────

def _append_rounds(parts, rounds):
    """Append previous round exchanges to prompt parts."""
    for r in rounds:
        rnd = r["round"]
        parts.append(f"\n---\n## Round {rnd} Critique\n\n{r['critique']}\n")
        defense = r.get("defense")
        if defense:
            parts.append(f"\n## Round {rnd} Defense\n\n{defense}\n")


def build_critic_prompt(plan, rounds, round_num):
    parts = [CRITIC_SYSTEM, "\n---\n", f"# Original Plan\n\n{plan}\n"]
    _append_rounds(parts, rounds)
    parts.append(f"\n---\nRound {round_num} critique to write now.\n")
    return "".join(parts)


def build_defense_prompt(plan, rounds, latest_critique, round_num):
    parts = [DEFENDER_SYSTEM, "\n---\n", f"# Original Plan\n\n{plan}\n"]
    # Previous rounds (exclude latest)
    _append_rounds(parts, rounds[:-1] if rounds else [])
    parts.append(f"\n---\n## Round {round_num} Critique (just received)\n\n{latest_critique}\n")
    parts.append(f"\n---\nRound {round_num} defense to write now.\n")
    return "".join(parts)


def build_synthesis_prompt(plan, rounds):
    parts = [SYNTHESIS_SYSTEM, "\n---\n", f"# Original Plan\n\n{plan}\n"]
    _append_rounds(parts, rounds)
    parts.append("\n---\nWrite final synthesis now.\n")
    return "".join(parts)


# ── Report generation ────────────────────────────────────────────────────────

def generate_report(plan_path, origin, counter, rounds, synthesis, started, ended):
    plan_name = os.path.basename(plan_path)
    lines = [
        f"# Cross-Validation: {plan_name}\n",
        f"> Started: {started}  ",
        f"> Ended: {ended}  ",
        f"> Origin (defender): {origin}  ",
        f"> Counter (critic): {counter}  ",
        f"> Rounds: {len(rounds)}\n",
        "---\n",
    ]

    for r in rounds:
        rnd = r["round"]
        lines.append(f"## Round {rnd}\n")
        lines.append(f"### Critique ({counter})\n")
        lines.append(r["critique"])
        lines.append("\n")
        defense = r.get("defense")
        if defense:
            lines.append(f"### Defense ({origin})\n")
            lines.append(defense)
            lines.append("\n")
        lines.append("---\n")

    lines.append("## Synthesis\n")
    lines.append(synthesis)
    lines.append("\n")

    return "\n".join(lines)


# ── Main ─────────────────────────────────────────────────────────────────────

def main():
    parser = argparse.ArgumentParser(
        description="Codex-Claude adversarial cross-validation"
    )
    parser.add_argument("--plan", required=True, help="Plan file to validate (.md)")
    parser.add_argument(
        "--origin", required=True, choices=["codex", "claude"],
        help="Which model authored the plan (defender)",
    )
    parser.add_argument("--max-rounds", type=int, default=3, help="Max rounds (1-3)")
    parser.add_argument(
        "--output-dir",
        default=default_output_dir(),
        help="Output directory",
    )
    parser.add_argument("--timeout", type=int, default=600, help="Per-call timeout (sec)")
    args = parser.parse_args()

    max_rounds = max(1, min(3, args.max_rounds))
    counter = "claude" if args.origin == "codex" else "codex"

    plan_path = os.path.expanduser(args.plan)
    if not os.path.isfile(plan_path):
        print(f"[ERROR] Plan file not found: {plan_path}", file=sys.stderr)
        sys.exit(1)

    with open(plan_path, "r") as f:
        plan = f.read()

    if len(plan) > 200_000:
        print("[WARN] Plan exceeds 200KB", file=sys.stderr)

    os.makedirs(args.output_dir, exist_ok=True)
    started = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    rounds = []

    print("=== Cross-Validation Start ===")
    print(f"Plan: {plan_path}")
    print(f"Origin (defender): {args.origin}")
    print(f"Counter (critic): {counter}")
    print(f"Max rounds: {max_rounds}")
    print()

    for rnd in range(1, max_rounds + 1):
        # Critic turn
        print(f"--- Round {rnd}/{max_rounds}: Critique ({counter}) ---")
        critic_prompt = build_critic_prompt(plan, rounds, rnd)
        critique = invoke_model(counter, critic_prompt, args.timeout)

        if critique.startswith("[ERROR]"):
            print(f"  CRITIC ERROR: {critique[:200]}", file=sys.stderr)
            rounds.append({"round": rnd, "critique": critique, "defense": None})
            break

        print(f"  Critique received ({len(critique)} chars)")
        round_entry = {"round": rnd, "critique": critique, "defense": None}

        # Defense turn (skip on last round)
        if rnd < max_rounds:
            print(f"--- Round {rnd}/{max_rounds}: Defense ({args.origin}) ---")
            defense_prompt = build_defense_prompt(
                plan, rounds + [round_entry], critique, rnd
            )
            defense = invoke_model(args.origin, defense_prompt, args.timeout)

            if defense.startswith("[ERROR]"):
                print(f"  DEFENSE ERROR: {defense[:200]}", file=sys.stderr)
                round_entry["defense"] = defense
                rounds.append(round_entry)
                break

            print(f"  Defense received ({len(defense)} chars)")
            round_entry["defense"] = defense

        rounds.append(round_entry)

    # Synthesis
    print(f"\n--- Synthesis ({counter}) ---")
    synth_prompt = build_synthesis_prompt(plan, rounds)
    synthesis = invoke_model(counter, synth_prompt, args.timeout)
    print(f"  Synthesis received ({len(synthesis)} chars)")

    ended = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")

    # Generate and save report
    report = generate_report(plan_path, args.origin, counter, rounds, synthesis, started, ended)

    ts = datetime.datetime.now().strftime("%Y%m%d-%H%M")
    filename = f"xv-{ts}-{args.origin}.md"
    output_path = os.path.join(args.output_dir, filename)

    with open(output_path, "w") as f:
        f.write(report)

    print(f"\n=== Cross-Validation Complete ===")
    print(f"Report: {output_path}")
    print(f"Rounds: {len(rounds)}")
    print(f"Duration: {started} -> {ended}")


if __name__ == "__main__":
    main()
