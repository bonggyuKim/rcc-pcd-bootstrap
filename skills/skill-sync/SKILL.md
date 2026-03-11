---
name: skill-sync
description: Distribute skills from central 99_Skills to each tool's directory via symlinks. Use when adding a new skill, changing skill targets, or after pulling Obsidian Sync updates that include new skills.
---

Use this skill to synchronize skills across Codex, Claude Code, and Claw-Empire.

## Run

```bash
python3 ~/ObsidianVault/RemoteVault/99_Skills/skill-sync/scripts/sync_skills.py \
  --central ~/ObsidianVault/RemoteVault/99_Skills \
  --verbose
```

Dry-run (preview only):
```bash
python3 ~/ObsidianVault/RemoteVault/99_Skills/skill-sync/scripts/sync_skills.py \
  --central ~/ObsidianVault/RemoteVault/99_Skills \
  --verbose --dry-run
```

## How it works

1. Reads `manifest.json` from the central `99_Skills/` directory (or auto-discovers skill directories with `SKILL.md`)
2. For each skill, creates symlinks in each target tool's expected location:
   - **Codex**: `~/.codex/skills/{name}/` (directory symlink)
   - **Claude Code**: `~/.claude/commands/{name}.md` (file symlink to SKILL.md)
   - **Claw-Empire**: `~/claw-empire/tools/{name}/` (directory symlink)
3. Existing correct symlinks are skipped; wrong-target symlinks are updated; real files/dirs are never overwritten.

## Adding a new skill

1. Create a directory in `99_Skills/{skill-name}/`
2. Add a `SKILL.md` with `name` and `description` frontmatter
3. Add scripts under `scripts/` if needed
4. Add an entry to `manifest.json` with `"targets"` array
5. Run the sync command above

## manifest.json format

```json
{
  "skill-name": {
    "targets": ["codex", "claude", "claw-empire"]
  }
}
```

If `manifest.json` is absent, auto-discovery assigns all skills to `["codex", "claude"]` by default.
