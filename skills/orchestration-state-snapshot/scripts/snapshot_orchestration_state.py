#!/usr/bin/env python3
import json
import sqlite3
import subprocess
from datetime import datetime, timezone
from pathlib import Path

HOME = Path.home()
USERNAME = subprocess.check_output(["whoami"], text=True).strip()
OUT_ROOT = HOME / ".local" / "state" / "orchestration-state-snapshot"
SNAPSHOT_DIR = OUT_ROOT / "snapshot"
LAUNCH_AGENTS_DIR = HOME / "Library" / "LaunchAgents"
REMOTECC_DIR = HOME / ".remotecc"
PCD_DB = HOME / ".local" / "state" / "pixel-claw-dashboard" / "prod" / "pixel-claw-dashboard.sqlite"

# Configurable launchd label prefixes to capture
LAUNCHD_LABEL_PREFIXES = [
    f"com.{USERNAME}.",
]
LAUNCHD_LABEL_EXACT = [
    "com.pixelclaw.dashboard",
]


def sanitize(value):
    if isinstance(value, dict):
        out = {}
        for key, item in value.items():
            lowered = key.lower()
            if lowered in {"token", "apikey", "api_key", "password", "secret", "webhooktoken"}:
                out[key] = "<REDACTED>"
            elif lowered.endswith(("token", "secret", "apikey", "password")):
                out[key] = "<REDACTED>"
            else:
                out[key] = sanitize(item)
        return out
    if isinstance(value, list):
        return [sanitize(item) for item in value]
    return value


def write_json(path: Path, value) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def read_json(path: Path):
    if not path.exists():
        return None
    return json.loads(path.read_text(encoding="utf-8"))


def plist_to_json(path: Path):
    raw = subprocess.check_output(
        ["plutil", "-convert", "json", "-o", "-", str(path)],
        text=True,
    )
    return json.loads(raw)


def snapshot_launchagents() -> list[str]:
    captured: list[str] = []
    if not LAUNCH_AGENTS_DIR.exists():
        return captured

    for plist in sorted(LAUNCH_AGENTS_DIR.glob("*.plist")):
        label = plist.stem
        if not (
            any(label.startswith(prefix) for prefix in LAUNCHD_LABEL_PREFIXES)
            or label in LAUNCHD_LABEL_EXACT
        ):
            continue
        write_json(SNAPSHOT_DIR / "launchd" / f"{label}.json", plist_to_json(plist))
        captured.append(label)
    return captured


def snapshot_pcd_db() -> dict:
    if not PCD_DB.exists():
        return {"available": False}

    conn = sqlite3.connect(str(PCD_DB))
    conn.row_factory = sqlite3.Row
    try:
        agents = []
        for row in conn.execute("SELECT * FROM agents ORDER BY created_at"):
            item = dict(row)
            keep = {
                "id",
                "role_id",
                "name",
                "name_ko",
                "cli_provider",
                "discord_channel_id",
                "discord_channel_id_alt",
                "discord_channel_id_codex",
                "status",
                "stats_xp",
            }
            if "role_id" not in item:
                candidate_keys = [
                    key for key in item.keys()
                    if key.endswith("_id") and key not in keep
                ]
                if candidate_keys:
                    item["role_id"] = item.pop(candidate_keys[0])
            agents.append({k: v for k, v in item.items() if k in keep})
        settings: dict[str, object] = {}
        for row in conn.execute("SELECT key, value FROM settings ORDER BY key"):
            value = row["value"]
            try:
                settings[row["key"]] = sanitize(json.loads(value))
            except Exception:
                settings[row["key"]] = value
        dispatched = [
            dict(row)
            for row in conn.execute(
                """
                SELECT session_key, provider, model, status, linked_agent_id, last_seen_at
                FROM dispatched_sessions
                ORDER BY last_seen_at DESC
                LIMIT 50
                """
            )
        ]
        summary = {
            "available": True,
            "agents": agents,
            "settings": settings,
            "dispatched_sessions": dispatched,
        }
        write_json(SNAPSHOT_DIR / "pcd" / "runtime-summary.json", summary)
        return summary
    finally:
        conn.close()


def snapshot_remotecc() -> dict:
    role_map = sanitize(read_json(REMOTECC_DIR / "role_map.json") or {})
    bot_settings = sanitize(read_json(REMOTECC_DIR / "bot_settings.json") or {})
    write_json(SNAPSHOT_DIR / "remotecc" / "role_map.json", role_map)
    write_json(SNAPSHOT_DIR / "remotecc" / "bot_settings.sanitized.json", bot_settings)
    return {
        "role_map": bool(role_map),
        "bot_settings": bool(bot_settings),
    }

def main() -> int:
    ts = datetime.now(timezone.utc).astimezone().strftime("%Y%m%d-%H%M%S")
    SNAPSHOT_DIR.mkdir(parents=True, exist_ok=True)

    launchd_labels = snapshot_launchagents()
    remotecc = snapshot_remotecc()
    pcd = snapshot_pcd_db()

    summary = {
        "timestamp": ts,
        "snapshot_dir": str(SNAPSHOT_DIR),
        "launchd_labels": launchd_labels,
        "remotecc": remotecc,
        "pcd_available": pcd.get("available", False),
    }
    write_json(SNAPSHOT_DIR / "summary.json", summary)
    print(f"SNAPSHOT_OK ts={ts} launchd={len(launchd_labels)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
