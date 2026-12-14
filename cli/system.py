from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path

from cli.paths import REPO_ROOT, format_command, split_dry_run
from cli.system_deploy import (
    DESKTOP_DEPLOY_FILES,
    USER_OVERRIDE_STUBS,
    cmd_apply,
    deploy_file,
    deploy_shell_dir,
    display_defaults,
    ensure_override_stubs,
)
from cli.system_doctor import DOCTOR_BINARIES, check_quickshell_qt, cmd_doctor
from cli.theme import sync_theme_files


def cmd_request(args: list[str]) -> int:
    if not args or not Path(args[0]).is_absolute():
        print("Usage: veyra request /absolute/program [args...]", file=sys.stderr)
        return 2
    if not Path(args[0]).is_file() or not os.access(args[0], os.X_OK):
        print("Expected an executable file.", file=sys.stderr)
        return 2
    try:
        status = subprocess.run(
            ["qs", "-c", "veyra", "ipc", "call", "requests", "status"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        status = None
    if status and status.stdout.strip() == "pending":
        print("Another administrator request is pending. Wait for it to finish.", file=sys.stderr)
        return 1
    if not status or status.returncode or status.stdout.strip() != "ready":
        print("Veyra authentication is unavailable.", file=sys.stderr)
        return 1
    print(f"Requested command: {format_command(args)}", file=sys.stderr)
    print("Review the request at the shield in the Veyra bar.", file=sys.stderr, flush=True)
    os.execv("/usr/bin/pkexec", ["pkexec", "--disable-internal-agent", *args])


def cmd_lock(args: list[str]) -> int:
    if args:
        print("Usage: veyra lock", file=sys.stderr)
        return 1
    if not shutil.which("qs"):
        print("Error: 'qs' (Quickshell) not found in PATH.", file=sys.stderr)
        return 1
    return subprocess.run(["qs", "-c", "veyra", "ipc", "call", "lock", "lock"], check=False).returncode


def cmd_update(args: list[str]) -> int:
    remaining, dry_run = split_dry_run(args)
    if remaining:
        print("Usage: veyra update [--dry-run]", file=sys.stderr)
        return 1

    git_cmd = ["git", "-C", str(REPO_ROOT), "pull", "--ff-only"]
    if dry_run:
        print(format_command(git_cmd))
        print("[dry-run] sync theme fragments (preserving user overrides)")
        return 0

    if not shutil.which("git"):
        print("Error: 'git' not found in PATH.", file=sys.stderr)
        return 1

    proc = subprocess.run(git_cmd, check=False)
    if proc.returncode != 0:
        return proc.returncode

    for path in sync_theme_files():
        print(f"Synced {path}")
    return 0
