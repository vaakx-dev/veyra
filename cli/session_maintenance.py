from __future__ import annotations

import json
import subprocess
from collections.abc import Callable

from cli.process import read, run

AUTO = "Veyra scheduled snapshot"
PERIODS = {"Hourly": 3600, "Daily": 86400, "Weekly": 604800}


def snapshot(config: str, *, run_cmd: Callable[..., str] = run) -> None:
    run_cmd("snapper", "-c", config, "create", "--description", AUTO, timeout=90)


def prune_snapshots(config: str, keep: int, *, run_cmd: Callable[..., str] = run) -> None:
    if keep not in (5, 10, 20, 50):
        return
    listing = json.loads(run_cmd("snapper", "--jsonout", "-c", config, "list", "--columns", "number,description"))
    ids = sorted(r["number"] for r in listing[config] if r["description"] == AUTO and r["number"] > 0)
    for number in ids[:-keep]:
        run_cmd("snapper", "-c", config, "delete", str(number), timeout=60)


def notify(text: str) -> None:
    read("qs", "-c", "veyra", "ipc", "call", "notifications", "push", "Veyra", text)


def _is_due(state: dict, key: str, period: str | None, now: float) -> bool:
    interval = PERIODS.get(period or "")
    return bool(interval and now - state.get(key, 0) >= interval)


def _attempt(
    state: dict,
    task: str,
    notify_fn: Callable[[str], None],
    action: Callable[..., object],
    *args: object,
) -> bool:
    try:
        action(*args)
        state.pop(task + "Error", None)
        return True
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        if not state.get(task + "Error"):
            notify_fn("Couldn’t complete " + task)
        state[task + "Error"] = True
        return False


def _check_updates(prefs: dict, state: dict, notify_fn: Callable[[str], None]) -> None:
    result = subprocess.run(["checkupdates"], capture_output=True, text=True, timeout=150, check=False)
    if result.returncode not in (0, 2):
        raise ValueError("Update check failed")
    count = len(result.stdout.splitlines())
    state["available"] = count
    if count and prefs.get("notify", True):
        notify_fn(f"{count} package updates available")


def _maintain_snapshots(
    prefs: dict,
    state: dict,
    now: float,
    *,
    snapshot_fn: Callable[[str], None],
    prune_fn: Callable[[str, int], None],
    notify_fn: Callable[[str], None],
) -> None:
    for config in ("root", "home"):
        period = prefs.get(config)
        retry = config + "PruneRetry"
        if period not in PERIODS:
            state.pop(retry, None)
            continue
        if _is_due(state, config, period, now):
            if not _attempt(state, config + " snapshot", notify_fn, snapshot_fn, config):
                continue
            state[config] = now
        elif retry not in state or now < state[retry]:
            continue
        if _attempt(state, config + " cleanup", notify_fn, prune_fn, config, prefs.get("keep", 10)):
            state.pop(retry, None)
        else:
            state[retry] = now + 300


def _record_open_windows(settings: dict, state: dict) -> None:
    if not settings.get("startup", {}).get("restore"):
        state.pop("windows", None)
        return
    windows = read("niri", "msg", "-j", "windows")
    if windows:
        state["windows"] = sorted(
            {
                w["app_id"]
                for w in json.loads(windows)
                if w.get("app_id") and w["app_id"] != "org.quickshell"
            }
        )


def housekeeping(
    settings: dict,
    state: dict,
    now: float,
    *,
    snapshot_fn: Callable[[str], None] = snapshot,
    prune_fn: Callable[[str, int], None] = prune_snapshots,
    notify_fn: Callable[[str], None] = notify,
    run_cmd: Callable[..., str] = run,
) -> None:
    prefs = settings.get("maintenance", {})

    if _is_due(state, "check", prefs.get("updates"), now) and _attempt(
        state, "update check", notify_fn, _check_updates, prefs, state, notify_fn
    ):
        state["check"] = now

    _maintain_snapshots(
        prefs,
        state,
        now,
        snapshot_fn=snapshot_fn,
        prune_fn=prune_fn,
        notify_fn=notify_fn,
    )

    days = prefs.get("trash", 0)
    if (
        days in (30, 90)
        and _is_due(state, "trash", "Daily", now)
        and _attempt(state, "Trash cleanup", notify_fn, lambda: run_cmd("trash-empty", str(days), timeout=120))
    ):
        state["trash"] = now

    if prefs.get("diagnostics"):
        state["lastRun"] = int(now)
        state["errors"] = sum(key.endswith("Error") for key in state)
    else:
        for key in ("lastRun", "errors"):
            state.pop(key, None)

    _record_open_windows(settings, state)
