from __future__ import annotations

import contextlib
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

from cli.paths import (
    REPO_ROOT,
    atomic_write_json,
    load_json,
    load_resolved,
    user_config_dir,
    user_home,
)
from cli.process import read, run

LID_ACTIONS = ("Lock", "Ignore", "Suspend")
LOCK = "qs -c veyra ipc call lock lock"
AUTO = "Veyra scheduled snapshot"
PERIODS = {"Hourly": 3600, "Daily": 86400, "Weekly": 604800}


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


def startup(settings: dict, state: dict) -> None:
    apps = settings.get("startup", {})
    selected = set(apps.get("enabled", []))
    if apps.get("restore"):
        selected.update(state.get("windows", []))
    if not selected or not shutil.which("gio"):
        return
    roots = [Path(os.getenv("XDG_DATA_HOME") or user_home() / ".local/share")]
    roots.extend(Path(d) for d in os.getenv("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":") if d)
    entries = {}
    for base in roots:
        for path in (base / "applications").glob("*.desktop"):
            entries.setdefault(path.stem.casefold(), path)
            with contextlib.suppress(OSError, UnicodeError):
                for line in path.read_text().splitlines():
                    if line.startswith("StartupWMClass="):
                        entries.setdefault(line.split("=", 1)[1].casefold(), path)
                        break
    launched = set()
    for app in sorted(selected):
        if not isinstance(app, str) or not app or "/" in app or app.startswith((".", "-")):
            continue
        path = entries.get(app.casefold())
        if path and path not in launched:
            launched.add(path)
            subprocess.Popen(["gio", "launch", str(path)])


def snapshot(config: str) -> None:
    run("snapper", "-c", config, "create", "--description", AUTO, timeout=90)


def prune_snapshots(config: str, keep: int) -> None:
    if keep not in (5, 10, 20, 50):
        return
    listing = json.loads(run("snapper", "--jsonout", "-c", config, "list", "--columns", "number,description"))
    ids = sorted(r["number"] for r in listing[config] if r["description"] == AUTO and r["number"] > 0)
    for number in ids[:-keep]:
        run("snapper", "-c", config, "delete", str(number), timeout=60)


def notify(text):
    read("qs", "-c", "veyra", "ipc", "call", "notifications", "push", "Veyra", text)


def housekeeping(settings: dict, state: dict, now: float) -> None:
    prefs = settings.get("maintenance", {})

    def due(key, period):
        interval = PERIODS.get(period)
        return bool(interval and now - state.get(key, 0) >= interval)

    def attempt(task, action, *args):
        try:
            action(*args)
            state.pop(task + "Error", None)
            return True
        except (OSError, ValueError, KeyError, subprocess.SubprocessError):
            if not state.get(task + "Error"):
                notify("Couldn’t complete " + task)
            state[task + "Error"] = True
            return False

    def check():
        result = subprocess.run(["checkupdates"], capture_output=True, text=True, timeout=150, check=False)
        if result.returncode not in (0, 2):
            raise ValueError("Update check failed")
        count = len(result.stdout.splitlines())
        state["available"] = count
        if count and prefs.get("notify", True):
            notify(f"{count} package updates available")

    if due("check", prefs.get("updates")) and attempt("update check", check):
        state["check"] = now
    for config in ("root", "home"):
        period = prefs.get(config)
        retry = config + "PruneRetry"
        if period not in PERIODS:
            state.pop(retry, None)
            continue
        if due(config, period):
            if not attempt(config + " snapshot", snapshot, config):
                continue
            state[config] = now
        elif retry not in state or now < state[retry]:
            continue
        if attempt(config + " cleanup", prune_snapshots, config, prefs.get("keep", 10)):
            state.pop(retry, None)
        else:
            state[retry] = now + 300
    days = prefs.get("trash", 0)
    if (
        days in (30, 90)
        and due("trash", "Daily")
        and attempt("Trash cleanup", lambda: run("trash-empty", str(days), timeout=120))
    ):
        state["trash"] = now
    if prefs.get("diagnostics"):
        state["lastRun"] = int(now)
        state["errors"] = sum(key.endswith("Error") for key in state)
    else:
        for key in ("lastRun", "errors"):
            state.pop(key, None)
    if settings.get("startup", {}).get("restore"):
        windows = read("niri", "msg", "-j", "windows")
        if windows:
            state["windows"] = sorted(
                {
                    w["app_id"]
                    for w in json.loads(windows)
                    if w.get("app_id") and w["app_id"] != "org.quickshell"
                }
            )
    else:
        state.pop("windows", None)


def stop(process: subprocess.Popen) -> None:
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def session_commands(config: dict) -> dict[str, list[str] | None]:
    power = config.get("power", {})
    clipboard = config.get("clipboard", {})
    commands = {"idle": idle_command(power), "clipboard": None, "lid": None}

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


def supervise() -> None:
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    state_file = Path(os.getenv("XDG_STATE_HOME") or user_home() / ".local/state") / "veyra/session.json"
    state = {}
    with contextlib.suppress(OSError, ValueError):
        state = load_json(state_file)
    children: dict[str, subprocess.Popen] = {}
    config = {}
    last = None
    saved = dict(state)
    next_check = 0
    path = user_config_dir() / "config.json"

    def manage(name, args):
        child = children.get(name)
        if child and child.args == args and child.poll() is None:
            return
        if child:
            stop(child)
            del children[name]
        if args and shutil.which(args[0]):
            with contextlib.suppress(OSError):
                children[name] = subprocess.Popen(args)

    try:
        while (runtime / os.environ["WAYLAND_DISPLAY"]).is_socket():
            if os.getenv("NIRI_SOCKET") and not Path(os.environ["NIRI_SOCKET"]).is_socket():
                break
            try:
                stamp = path.stat().st_mtime_ns
            except FileNotFoundError:
                stamp = 0
            if stamp != last:
                with contextlib.suppress(OSError, ValueError):
                    config = load_resolved("config.json")
                first = last is None
                last = stamp
                next_check = 0
                if first:
                    with contextlib.suppress(OSError):
                        startup(config, state)
            for name, command in session_commands(config).items():
                manage(name, command)
            now = time.time()
            if now >= next_check:
                next_check = now + 30
                with contextlib.suppress(OSError, ValueError, KeyError):
                    housekeeping(config, state, now)
                if state != saved:
                    with contextlib.suppress(OSError):
                        atomic_write_json(state_file, state)
                        saved = dict(state)
            time.sleep(1)
    finally:
        for child in children.values():
            stop(child)
        if config.get("clipboard", {}).get("clearOnLogout", False):
            read("cliphist", "wipe")


def handle_lid_close(action: str) -> None:
    try:
        run("qs", "-c", "veyra", "ipc", "call", "lock", "lock")
        if action != "Suspend":
            return
        for _ in range(20):
            if run("qs", "-c", "veyra", "ipc", "call", "lock", "status", timeout=1) == "secure":
                run("systemctl", "suspend", timeout=120)
                return
            time.sleep(0.1)
    except (OSError, subprocess.SubprocessError):
        return


def cmd_session(args: list[str]) -> int:
    if os.getenv("VEYRA_SPACE") or not os.getenv("WAYLAND_DISPLAY"):
        return 0
    if len(args) == 2 and args[0] == "lid" and args[1] in LID_ACTIONS:
        path = next(Path("/proc/acpi/button/lid").glob("*/state"), None)
        if path is None:
            return 0
        was_open = False
        parent = os.getppid()
        while parent == os.getppid():
            try:
                opened = "open" in path.read_text()
            except OSError:
                return 0
            if was_open and not opened and args[1] != "Ignore":
                handle_lid_close(args[1])
            was_open = opened
            time.sleep(0.5)
        return 0
    if args:
        return 1
    import fcntl

    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    signal.signal(signal.SIGHUP, lambda *_: sys.exit(0))
    with (Path(os.environ["XDG_RUNTIME_DIR"]) / "veyra-session.lock").open("w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0
        supervise()
    return 0
