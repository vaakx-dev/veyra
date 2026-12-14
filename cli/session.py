from __future__ import annotations

import contextlib
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

from cli.paths import atomic_write_json, load_json, load_resolved, user_config_dir, user_home
from cli.process import read, run
from cli.session_jobs import LID_ACTIONS, LOCK, idle_command, session_commands, startup
from cli.session_maintenance import (
    AUTO,
    PERIODS,
    housekeeping as _housekeeping,
    notify,
    prune_snapshots as _prune_snapshots,
    snapshot as _snapshot,
)


def snapshot(config: str) -> None:
    _snapshot(config, run_cmd=run)


def prune_snapshots(config: str, keep: int) -> None:
    _prune_snapshots(config, keep, run_cmd=run)


def housekeeping(settings: dict, state: dict, now: float) -> None:
    _housekeeping(
        settings,
        state,
        now,
        snapshot_fn=snapshot,
        prune_fn=prune_snapshots,
        notify_fn=notify,
        run_cmd=run,
    )


def stop(process: subprocess.Popen) -> None:
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def _sync_watcher(children: dict[str, subprocess.Popen], name: str, args: list[str] | None) -> None:
    child = children.get(name)
    if child and child.args == args and child.poll() is None:
        return
    if child:
        stop(child)
        del children[name]
    if args and shutil.which(args[0]):
        with contextlib.suppress(OSError):
            children[name] = subprocess.Popen(args)


def supervise() -> None:
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    state_file = Path(os.getenv("XDG_STATE_HOME") or user_home() / ".local/state") / "veyra/session.json"
    state: dict = {}
    with contextlib.suppress(OSError, ValueError):
        state = load_json(state_file)
    children: dict[str, subprocess.Popen] = {}
    config: dict = {}
    last: int | None = None
    saved = dict(state)
    next_check = 0.0
    path = user_config_dir() / "config.json"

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
                next_check = 0.0
                if first:
                    with contextlib.suppress(OSError):
                        startup(config, state)
            for name, command in session_commands(config).items():
                _sync_watcher(children, name, command)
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


def _watch_lid(action: str) -> int:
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
        if was_open and not opened and action != "Ignore":
            handle_lid_close(action)
        was_open = opened
        time.sleep(0.5)
    return 0


def cmd_session(args: list[str]) -> int:
    if os.getenv("VEYRA_SPACE") or not os.getenv("WAYLAND_DISPLAY"):
        return 0
    if len(args) == 2 and args[0] == "lid" and args[1] in LID_ACTIONS:
        return _watch_lid(args[1])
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
