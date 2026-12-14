from __future__ import annotations

import contextlib
import os
import shutil
import subprocess
from pathlib import Path

from cli.paths import REPO_ROOT, user_home

LID_ACTIONS = ("Lock", "Ignore", "Suspend")
LOCK = "qs -c veyra ipc call lock lock"


def idle_command(power: dict) -> list[str]:
    lock = power.get("lock", 5)
    if lock not in (1, 2, 5, 10, 15, 30, 60):
        lock = 5
    args = ["swayidle", "-w", "timeout", str(lock * 60), LOCK, "before-sleep", LOCK]
    dim = power.get("dim", 0)
    if dim in (1, 2, 5, 10, 15) and shutil.which("brightnessctl"):
        args += [
            "timeout",
            str(dim * 60),
            "brightnessctl -c backlight -n 1 -s set 70%-",
            "resume",
            "brightnessctl -c backlight -r",
        ]
    suspend = power.get("suspend", 0)
    if suspend in (5, 10, 15, 30, 60, 120):
        args += ["timeout", str(suspend * 60), LOCK + " && systemctl suspend"]
    return args


def _desktop_entries() -> dict[str, Path]:
    roots = [Path(os.getenv("XDG_DATA_HOME") or user_home() / ".local/share")]
    roots.extend(Path(d) for d in os.getenv("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":") if d)
    entries: dict[str, Path] = {}
    for base in roots:
        for path in (base / "applications").glob("*.desktop"):
            entries.setdefault(path.stem.casefold(), path)
            with contextlib.suppress(OSError, UnicodeError):
                for line in path.read_text().splitlines():
                    if line.startswith("StartupWMClass="):
                        entries.setdefault(line.split("=", 1)[1].casefold(), path)
                        break
    return entries


def startup(settings: dict, state: dict) -> None:
    apps = settings.get("startup", {})
    selected = set(apps.get("enabled", []))
    if apps.get("restore"):
        selected.update(state.get("windows", []))
    if not selected or not shutil.which("gio"):
        return
    entries = _desktop_entries()
    launched: set[Path] = set()
    for app in sorted(selected):
        if not isinstance(app, str) or not app or "/" in app or app.startswith((".", "-")):
            continue
        path = entries.get(app.casefold())
        if path and path not in launched:
            launched.add(path)
            subprocess.Popen(["gio", "launch", str(path)])


def session_commands(config: dict) -> dict[str, list[str] | None]:
    power = config.get("power", {})
    clipboard = config.get("clipboard", {})
    commands: dict[str, list[str] | None] = {"idle": idle_command(power), "clipboard": None, "lid": None}

    if clipboard.get("remember", True):
        limit = clipboard.get("limit", 750)
        if limit not in (50, 100, 250, 500, 750, 1000):
            limit = 750
        commands["clipboard"] = ["wl-paste", "--watch", "cliphist", "-max-items", str(limit), "store"]

    lid = power.get("lid")
    if lid in LID_ACTIONS:
        commands["lid"] = [
            "systemd-inhibit",
            "--what=handle-lid-switch",
            "--who=Veyra",
            "--why=User lid preferences",
            str(REPO_ROOT / "cli/veyra"),
            "session",
            "lid",
            lid,
        ]
    return commands
