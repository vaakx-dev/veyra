from __future__ import annotations

import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

from cli.paths import format_command, split_dry_run, user_home

SAND_MARKER_CONTENT = "enabled\n"
SAND_MARKER_LIMIT = 256 * 1024
SAND_STATUS_TIMEOUT = 5


def sand_root_dir() -> Path:
    return user_home() / ".sand"


def sand_agents_dir() -> Path:
    return sand_root_dir() / "agents"


def sand_marker_path() -> Path:
    return sand_agents_dir() / "veyra"


def find_sand_cli() -> Path | None:
    found = shutil.which("sand")
    if found:
        return Path(found)
    candidate = user_home() / ".local" / "bin" / "sand"
    return candidate if candidate.is_file() and os.access(candidate, os.X_OK) else None


def _check_dir_stat(path: Path, st: os.stat_result) -> str | None:
    if stat.S_ISLNK(st.st_mode):
        return f"Refusing symlinked directory: {path}"
    if not stat.S_ISDIR(st.st_mode):
        return f"Expected directory at {path}"
    return None


def _read_regular_file_nofollow(path: Path) -> tuple[str | None, str | None]:
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        return None, None
    except OSError as exc:
        return None, f"Unable to inspect {path}: {exc}"
    if stat.S_ISLNK(st.st_mode):
        return None, f"Refusing symlinked marker: {path}"
    if not stat.S_ISREG(st.st_mode):
        return None, f"Expected regular file at {path}"
    if st.st_size > SAND_MARKER_LIMIT:
        return None, f"Conflicting oversized file at {path}"
    try:
        fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0))
    except OSError as exc:
        return None, f"Unable to read {path}: {exc}"
    with os.fdopen(fd, "rb") as handle:
        opened = os.fstat(handle.fileno())
        if opened.st_ino != st.st_ino or opened.st_dev != st.st_dev or not stat.S_ISREG(opened.st_mode):
            return None, f"Conflicting file state at {path}"
        if opened.st_size > SAND_MARKER_LIMIT:
            return None, f"Conflicting oversized file at {path}"
        raw = handle.read(SAND_MARKER_LIMIT + 1)
    if len(raw) > SAND_MARKER_LIMIT or b"\x00" in raw:
        return None, f"Conflicting binary content in {path}"
    try:
        return raw.decode("utf-8"), None
    except UnicodeDecodeError:
        return None, f"Conflicting non-UTF-8 content in {path}"


def inspect_sand_marker() -> tuple[str, str | None, str | None]:
    for directory in (sand_root_dir(), sand_agents_dir()):
        try:
            st = os.lstat(directory)
        except FileNotFoundError:
            return "disabled", None, None
        except OSError as exc:
            return "conflict", f"Unable to inspect {directory}: {exc}", None
        if err := _check_dir_stat(directory, st):
            return "conflict", err, None

    marker = sand_marker_path()
    content, error = _read_regular_file_nofollow(marker)
    if error is not None:
        return "conflict", error, None
    if content is None:
        return "disabled", None, None
    if content.strip() == "enabled":
        return "enabled", None, content
    return "conflict", f"Conflicting content in {marker}", content


def _ensure_private_dir(path: Path) -> str | None:
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        path.mkdir(mode=0o700)
        os.chmod(path, 0o700)
        st = os.lstat(path)
    return _check_dir_stat(path, st)


def _atomic_write_private_marker(path: Path, content: str) -> None:
    fd, tmp_name = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    tmp_path = Path(tmp_name)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        try:
            existing = os.lstat(path)
        except FileNotFoundError:
            existing = None
        if existing is not None and (stat.S_ISLNK(existing.st_mode) or not stat.S_ISREG(existing.st_mode)):
            raise OSError(f"Refusing non-regular marker path: {path}")
        os.replace(tmp_path, path)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)
        raise


def enable_sand_integration(*, dry_run: bool = False) -> int:
    marker = sand_marker_path()
    status, error, content = inspect_sand_marker()
    if status == "conflict":
        print(error or f"Sand integration conflict at {marker}", file=sys.stderr)
        return 1
    if status == "enabled" and content == SAND_MARKER_CONTENT:
        print(f"{'[dry-run] ' if dry_run else ''}Sand integration already enabled ({marker})")
        return 0
    if dry_run:
        print(f"[dry-run] write {marker}")
        return 0
    for directory in (sand_root_dir(), sand_agents_dir()):
        if dir_error := _ensure_private_dir(directory):
            print(dir_error, file=sys.stderr)
            return 1
    try:
        _atomic_write_private_marker(marker, SAND_MARKER_CONTENT)
    except OSError as exc:
        print(f"Unable to enable Sand integration at {marker}: {exc}", file=sys.stderr)
        return 1
    print(f"Enabled Sand integration ({marker})")
    return 0


def disable_sand_integration(*, dry_run: bool = False) -> int:
    marker = sand_marker_path()
    status, error, _ = inspect_sand_marker()
    if status == "conflict":
        print(error or f"Sand integration conflict at {marker}", file=sys.stderr)
        return 1
    if status == "disabled":
        print(f"{'[dry-run] ' if dry_run else ''}Sand integration already disabled ({marker})")
        return 0
    if dry_run:
        print(f"[dry-run] remove {marker}")
        return 0
    try:
        st = os.lstat(marker)
    except FileNotFoundError:
        print(f"Sand integration already disabled ({marker})")
        return 0
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
        print(f"Refusing non-regular marker path: {marker}", file=sys.stderr)
        return 1
    marker.unlink()
    print(f"Disabled Sand integration ({marker})")
    return 0


def _query_sand_runtime(cli_path: Path | None) -> tuple[bool, str]:
    if cli_path is None:
        return False, "unavailable"
    try:
        proc = subprocess.run(
            [str(cli_path), "status"],
            capture_output=True,
            text=True,
            timeout=SAND_STATUS_TIMEOUT,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, f"error: {exc}"
    output = (proc.stdout or proc.stderr or "").strip()
    running = proc.returncode == 0 and "running" in output.lower()
    return running, output or ("running" if running else "stopped")


def sand_integration_summary(*, query_runtime: bool = False) -> dict[str, Any]:
    marker = sand_marker_path()
    status, error, _ = inspect_sand_marker()
    cli_path = find_sand_cli()
    summary: dict[str, Any] = {
        "state": status,
        "enabled": status == "enabled",
        "marker": str(marker),
        "installed": cli_path is not None,
        "cli": str(cli_path) if cli_path else None,
    }
    if error:
        summary["error"] = error
    if query_runtime:
        running, runtime_status = _query_sand_runtime(cli_path)
        summary["running"] = running
        summary["runtime_status"] = runtime_status
    return summary


def cmd_agents_sand(args: list[str]) -> int:
    action = args[0] if args else "status"
    rest = args[1:] if args else []

    if action == "status":
        as_json = False
        for token in rest:
            if token == "--json":
                as_json = True
            else:
                print(f"Unknown option: {token}", file=sys.stderr)
                return 1
        summary = sand_integration_summary(query_runtime=True)
        if as_json:
            print(json.dumps(summary, indent=2))
            return 0
        print(f"Integration: {summary['state']} ({summary['marker']})")
        if summary.get("error"):
            print(f"Error:       {summary['error']}")
        print(f"CLI:         {summary['cli'] or 'not found'}")
        print(f"Runtime:     {summary['runtime_status']}")
        return 0

    if action in ("enable", "disable", "open", "serve"):
        remaining, dry_run = split_dry_run(rest)
        if remaining:
            print(f"Usage: veyra agents sand {action} [--dry-run]", file=sys.stderr)
            return 1
        if action == "enable":
            return enable_sand_integration(dry_run=dry_run)
        if action == "disable":
            return disable_sand_integration(dry_run=dry_run)
        cli_path = find_sand_cli()
        if cli_path is None:
            print("Sand CLI not found on PATH or at ~/.local/bin/sand.", file=sys.stderr)
            return 1
        cmd = [str(cli_path), action]
        if dry_run:
            print(format_command(cmd))
            return 0
        return subprocess.run(cmd, check=False).returncode

    print(
        "Usage: veyra agents sand [status [--json] | enable [--dry-run] | "
        "disable [--dry-run] | open [--dry-run] | serve [--dry-run]]",
        file=sys.stderr,
    )
    return 1
