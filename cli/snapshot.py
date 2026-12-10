from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

from cli.paths import format_command

SNAPSHOT_CONFIGS: tuple[str, ...] = ("root", "home")


def find_limine_snapper_sync() -> str | None:
    found = shutil.which("limine-snapper-sync")
    if found:
        return found
    fallback = Path("/usr/local/bin/limine-snapper-sync")
    if fallback.is_file():
        return str(fallback)
    return None


def run_snapshot_command(cmd: list[str], *, dry_run: bool) -> int:
    if dry_run:
        print(format_command(cmd))
        return 0
    try:
        proc = subprocess.run(cmd, check=False)
    except FileNotFoundError:
        print(f"Missing binary: {cmd[0]}", file=sys.stderr)
        return 1
    return proc.returncode


def create_snapshot(description: str, *, config_name: str = "root", dry_run: bool = False) -> int:
    cmd = ["snapper", "-c", config_name, "create", "--description", description]
    rc = run_snapshot_command(cmd, dry_run=dry_run)
    if rc != 0:
        return rc
    if config_name == "root":
        sync_bin = find_limine_snapper_sync()
        if sync_bin:
            return run_snapshot_command([sync_bin], dry_run=dry_run)
    return 0


def parse_snapshot_flags(
    tokens: list[str],
    *,
    allow_config: bool = True,
    allow_json: bool = False,
) -> tuple[list[str], str, bool, bool] | None:
    config_name = "root"
    as_json = False
    dry_run = False
    positionals: list[str] = []
    idx = 0
    while idx < len(tokens):
        token = tokens[idx]
        if token == "--dry-run":
            dry_run = True
            idx += 1
        elif allow_json and token == "--json":
            as_json = True
            idx += 1
        elif allow_config and token in ("--config", "-c"):
            if idx + 1 >= len(tokens):
                print("Missing value for --config (expected root or home).", file=sys.stderr)
                return None
            config_name = tokens[idx + 1]
            idx += 2
        elif allow_config and token.startswith("--config="):
            config_name = token.split("=", 1)[1]
            idx += 1
        elif token.startswith("-"):
            print(f"Unknown option: {token}", file=sys.stderr)
            return None
        else:
            positionals.append(token)
            idx += 1

    if config_name not in SNAPSHOT_CONFIGS:
        print(f"Unsupported snapshot config: {config_name} (expected root or home)", file=sys.stderr)
        return None
    return positionals, config_name, as_json, dry_run


def cmd_snapshot(args: list[str]) -> int:
    if not args:
        action = "list"
        rest: list[str] = []
    else:
        action = args[0]
        rest = args[1:]

    if action == "list":
        parsed = parse_snapshot_flags(rest, allow_config=True, allow_json=True)
        if parsed is None:
            return 1
        positionals, config_name, as_json, dry_run = parsed
        if positionals:
            print("Usage: veyra snapshot list [--config root|home] [--json] [--dry-run]", file=sys.stderr)
            return 1
        cmd = ["snapper"]
        if as_json:
            cmd.append("--jsonout")
        cmd.extend(["-c", config_name, "list"])
        return run_snapshot_command(cmd, dry_run=dry_run)

    if action == "create":
        parsed = parse_snapshot_flags(rest, allow_config=True, allow_json=False)
        if parsed is None:
            return 1
        positionals, config_name, _, dry_run = parsed
        description = " ".join(positionals).strip() if positionals else "veyra-manual"
        return create_snapshot(description, config_name=config_name, dry_run=dry_run)

    if action == "rollback":
        parsed = parse_snapshot_flags(rest, allow_config=False, allow_json=False)
        if parsed is None:
            return 1
        positionals, _, _, dry_run = parsed
        if len(positionals) != 1 or not positionals[0].isdigit():
            print("Usage: veyra snapshot rollback <id> [--dry-run]", file=sys.stderr)
            return 1
        return run_snapshot_command(["snapper", "rollback", positionals[0]], dry_run=dry_run)

    if action == "delete":
        parsed = parse_snapshot_flags(rest, allow_config=True, allow_json=False)
        if parsed is None:
            return 1
        positionals, config_name, _, dry_run = parsed
        if len(positionals) != 1 or not positionals[0].isdigit():
            print("Usage: veyra snapshot delete <id> [--config root|home] [--dry-run]", file=sys.stderr)
            return 1
        return run_snapshot_command(["snapper", "-c", config_name, "delete", positionals[0]], dry_run=dry_run)

    print(
        "Usage: veyra snapshot [list [--config root|home] [--json] | "
        "create [description] [--config root|home] | rollback <id> | "
        "delete <id> [--config root|home]] [--dry-run]",
        file=sys.stderr,
    )
    return 1
