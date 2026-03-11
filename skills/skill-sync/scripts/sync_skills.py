#!/usr/bin/env python3
"""
Unified skill sync: ingest new skills from tool directories, then distribute
from central 99_Skills to each tool's directory.

Supports:
- Codex:       ~/.codex/skills/{name}/ (directory symlink)
- Claude Code: ~/.claude/commands/{name}.md (file symlink to SKILL.md, prompt-only skills)
- Claw-Empire: ~/claw-empire/tools/{name}/ (directory symlink)
- Project:     claude@~/path/to/project → project/.claude/commands/{name}.md

Usage:
  python3 sync_skills.py --central <99_Skills_path> [--dry-run] [--verbose]
"""

import argparse
import json
import shutil
from dataclasses import dataclass, field
from pathlib import Path


TOOL_TARGETS = {
    "codex": Path.home() / ".codex" / "skills",
    "claude": Path.home() / ".claude" / "commands",
    "claw-empire": Path.home() / "claw-empire" / "tools",
}

DEFAULT_TARGETS = ["codex", "claude"]

# Directories to ignore when scanning tool dirs for new skills
IGNORE_DIRS = {".system"}

# Skills that are system/built-in for a specific tool — never ingest
TOOL_SYSTEM_SKILLS: dict[str, set[str]] = {
    "codex": {"skill-creator", "skill-installer"},
    "claw-empire": {"playwright-mcp", "ppt_team_agent"},
}


@dataclass
class Stats:
    ingested: int = 0
    linked: int = 0
    skipped: int = 0
    updated: int = 0
    errors: list[str] = field(default_factory=list)


def read_manifest(central: Path) -> dict[str, dict]:
    """Read manifest.json if exists, otherwise auto-discover skills."""
    manifest_path = central / "manifest.json"
    if manifest_path.exists():
        with manifest_path.open() as f:
            return json.load(f)

    # Auto-discover: each subdirectory with SKILL.md is a skill
    skills = {}
    for skill_dir in sorted(central.iterdir()):
        if not skill_dir.is_dir():
            continue
        skill_md = skill_dir / "SKILL.md"
        if not skill_md.exists():
            continue
        skills[skill_dir.name] = {"targets": DEFAULT_TARGETS[:]}
    return skills


def write_manifest(central: Path, skills: dict[str, dict]):
    """Write manifest.json back to central directory."""
    manifest_path = central / "manifest.json"
    with manifest_path.open("w") as f:
        json.dump(skills, f, indent=2, ensure_ascii=False)
        f.write("\n")


def is_new_skill(path: Path, tool: str) -> bool:
    """Check if a path is a new skill (real dir/file, not symlink, has SKILL.md)."""
    if tool == "claude":
        # Claude commands: real .md file (not symlink)
        return path.is_file() and not path.is_symlink() and path.suffix == ".md"
    else:
        # Directory-based tools: real dir with SKILL.md
        if not path.is_dir() or path.is_symlink():
            return False
        return (path / "SKILL.md").exists() or (path / "skill.md").exists()


def ingest_from_tool(
    tool: str, tool_dir: Path, central: Path,
    skills: dict[str, dict], dry_run: bool, verbose: bool, stats: Stats,
):
    """Scan a tool directory for new skills and ingest them into central."""
    if not tool_dir.exists():
        return

    system_skills = TOOL_SYSTEM_SKILLS.get(tool, set())

    if tool == "claude":
        # Scan for real .md files
        for md_file in sorted(tool_dir.iterdir()):
            if not is_new_skill(md_file, tool):
                continue
            name = md_file.stem  # remove .md
            if name in skills:
                continue
            # Create skill directory in central
            dest = central / name
            if dest.exists():
                continue
            print(f"  INGEST {tool}: {name} (claude command -> 99_Skills)")
            if not dry_run:
                dest.mkdir(parents=True, exist_ok=True)
                shutil.copy2(str(md_file), str(dest / "SKILL.md"))
                md_file.unlink()
                md_file.symlink_to(dest / "SKILL.md")
            skills[name] = {"targets": DEFAULT_TARGETS[:]}
            stats.ingested += 1
    else:
        # Scan for real directories
        for entry in sorted(tool_dir.iterdir()):
            name = entry.name
            if name in IGNORE_DIRS or name.startswith("."):
                continue
            if name in system_skills:
                continue
            if not is_new_skill(entry, tool):
                continue
            if name in skills:
                # Already in manifest but exists as real dir (not yet symlinked)
                # This means it was in manifest but never ingested
                pass
            dest = central / name
            if dest.exists():
                continue
            print(f"  INGEST {tool}: {name}")
            if not dry_run:
                # cp -RL equivalent: copy following symlinks
                shutil.copytree(str(entry), str(dest), symlinks=False)
                # Normalize skill.md -> SKILL.md
                lower_skill_md = dest / "skill.md"
                upper_skill_md = dest / "SKILL.md"
                if lower_skill_md.exists() and not upper_skill_md.exists():
                    lower_skill_md.rename(upper_skill_md)
                # Replace original with symlink
                shutil.rmtree(str(entry))
                entry.symlink_to(dest)
            if name not in skills:
                skills[name] = {"targets": DEFAULT_TARGETS[:]}
            stats.ingested += 1


def resolve_link_target(skill_dir: Path, tool: str) -> Path:
    """Determine what to link for each tool type."""
    if tool == "claude":
        return skill_dir / "SKILL.md"
    return skill_dir


def create_link(src: Path, dst: Path, tool: str, dry_run: bool, verbose: bool, stats: Stats):
    """Create a symlink from dst -> src."""
    if dst.is_symlink():
        current_target = dst.resolve()
        expected_target = src.resolve()
        if current_target == expected_target:
            if verbose:
                print(f"  SKIP {tool}: {dst} (already linked)")
            stats.skipped += 1
            return
        # Wrong target — remove and re-link
        if not dry_run:
            dst.unlink()
        if verbose:
            print(f"  UPDATE {tool}: {dst} -> {src}")
        stats.updated += 1
    elif dst.exists():
        # Real file/dir exists — don't overwrite, warn
        stats.errors.append(f"{tool}: {dst} exists as real file/dir, not replacing")
        print(f"  WARN {tool}: {dst} exists (not a symlink), skipping")
        return
    else:
        if verbose:
            print(f"  LINK {tool}: {dst} -> {src}")
        stats.linked += 1

    if not dry_run:
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.symlink_to(src)


def resolve_project_target(target: str) -> tuple[str, Path]:
    """Resolve a target string to (tool_type, target_dir).

    Supports project-level targets via '@' syntax:
      "claude@~/ObsidianVault/CookingHeart" → ("claude", ~/ObsidianVault/CookingHeart/.claude/commands/)
      "codex@~/MyProject"                   → ("codex",  ~/MyProject/.codex/skills/)
    Plain targets fall back to TOOL_TARGETS.
    """
    if "@" not in target:
        return target, TOOL_TARGETS.get(target)

    tool, project_path = target.split("@", 1)
    project = Path(project_path).expanduser().resolve()
    if tool == "claude":
        return tool, project / ".claude" / "commands"
    elif tool == "codex":
        return tool, project / ".codex" / "skills"
    else:
        return tool, project / ".claude" / "commands"


def sync_skill(name: str, config: dict, central: Path, dry_run: bool, verbose: bool, stats: Stats):
    """Sync a single skill to its target tools."""
    skill_dir = central / name
    if not skill_dir.exists():
        stats.errors.append(f"{name}: skill directory not found")
        return

    targets = config.get("targets", DEFAULT_TARGETS[:])

    for target in targets:
        tool, target_base = resolve_project_target(target)
        if target_base is None:
            continue
        if not target_base.exists():
            if verbose:
                print(f"  SKIP {target}: target dir {target_base} doesn't exist")
            stats.skipped += 1
            continue

        src = resolve_link_target(skill_dir, tool)
        if tool == "claude":
            dst = target_base / f"{name}.md"
        else:
            dst = target_base / name

        create_link(src, dst, target, dry_run, verbose, stats)


def main():
    ap = argparse.ArgumentParser(description="Sync skills from central 99_Skills to tool directories")
    ap.add_argument("--central", required=True, help="Path to 99_Skills directory")
    ap.add_argument("--dry-run", action="store_true", help="Show what would be done without making changes")
    ap.add_argument("--verbose", "-v", action="store_true", help="Show detailed output")
    args = ap.parse_args()

    central = Path(args.central).expanduser().resolve()
    if not central.exists():
        raise SystemExit(f"Central directory not found: {central}")

    skills = read_manifest(central)
    stats = Stats()

    # Phase 1: Ingest new skills from all tool directories
    if args.verbose:
        print("=== Phase 1: Ingest new skills ===")
    for tool, tool_dir in TOOL_TARGETS.items():
        ingest_from_tool(tool, tool_dir, central, skills, args.dry_run, args.verbose, stats)

    if stats.ingested > 0 and not args.dry_run:
        write_manifest(central, skills)
        if args.verbose:
            print(f"  manifest.json updated ({stats.ingested} new)")
    elif args.verbose:
        print("  (no new skills)")

    # Phase 2: Distribute skills to all tool directories
    if args.verbose:
        print(f"\n=== Phase 2: Distribute ({len(skills)} skills) ===")

    for name, config in sorted(skills.items()):
        if args.verbose:
            print(f"[{name}]")
        sync_skill(name, config, central, args.dry_run, args.verbose, stats)

    mode = "DRY-RUN" if args.dry_run else "OK"
    print(
        f"\n{mode} ingested={stats.ingested} linked={stats.linked} "
        f"updated={stats.updated} skipped={stats.skipped} "
        f"errors={len(stats.errors)}"
    )
    if stats.errors:
        for e in stats.errors:
            print(f"  ERROR: {e}")


if __name__ == "__main__":
    main()
