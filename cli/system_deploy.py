from __future__ import annotations

import ctypes
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

from cli.agents import sync_agents_hub
from cli.desktop import sync_input_settings, sync_shortcuts
from cli.paths import (
    REPO_ROOT,
    atomic_write_text,
    backup_path_for,
    split_dry_run,
    user_config_dir,
    xdg_config_home,
)
from cli.theme import sync_theme_files

DESKTOP_DEPLOY_FILES: tuple[tuple[str, str], ...] = (
    ("desktop/niri/config.kdl", "niri/config.kdl"),
    ("desktop/ghostty/config", "ghostty/config"),
    ("desktop/fish/config.fish", "fish/config.fish"),
    ("desktop/micro/settings.json", "micro/settings.json"),
)

USER_OVERRIDE_STUBS: tuple[str, ...] = ("niri.kdl", "ghostty.conf", "fish.fish", "niri-display-settings.kdl")


def deploy_file(source: Path, target: Path, *, dry_run: bool) -> None:
    source_bytes = source.read_bytes()
    needs_backup = target.is_file() and target.read_bytes() != source_bytes
    backup = backup_path_for(target)

    if dry_run:
        if needs_backup:
            print(f"[dry-run] backup {target} -> {backup}")
        print(f"[dry-run] deploy {source} -> {target}")
        return

    target.parent.mkdir(parents=True, exist_ok=True)
    if needs_backup:
        shutil.copy2(target, backup)
        print(f"Backed up {target} -> {backup}")
    atomic_write_text(target, source.read_text(encoding="utf-8"))
    print(f"Deployed {target}")


def deploy_shell_dir(source: Path, target: Path, *, dry_run: bool) -> None:
    if not source.is_dir():
        return
    marker = target / ".veyra-managed"
    needs_backup = target.exists() and not marker.is_file()
    backup = backup_path_for(target)

    if dry_run:
        if needs_backup:
            print(f"[dry-run] backup {target} -> {backup}")
        print(f"[dry-run] deploy {source} -> {target}")
        return

    target.parent.mkdir(parents=True, exist_ok=True)
    if needs_backup:
        if backup.exists():
            if backup.is_dir():
                shutil.rmtree(backup)
            else:
                backup.unlink()
        shutil.move(str(target), str(backup))
        print(f"Backed up {target} -> {backup}")

    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        staged = Path(tmp) / target.name
        shutil.copytree(source, staged)
        if (staged / "config/Source.js").is_file():
            root = json.dumps(str(source.resolve().parent))
            atomic_write_text(staged / "config/Source.js", f".pragma library\nvar root = {root}\n")
        atomic_write_text(staged / marker.name, "managed-by-veyra\n")
        if target.exists():
            renameat2 = ctypes.CDLL(None, use_errno=True).renameat2
            at_fdcwd, rename_exchange = -100, 2
            if renameat2(at_fdcwd, os.fsencode(staged), at_fdcwd, os.fsencode(target), rename_exchange):
                error = ctypes.get_errno()
                raise OSError(error, os.strerror(error), target)
        else:
            staged.rename(target)
    print(f"Deployed {target}")


def ensure_override_stubs(*, dry_run: bool) -> None:
    target_dir = user_config_dir()
    for name in USER_OVERRIDE_STUBS:
        stub = target_dir / name
        if stub.exists():
            continue
        if dry_run:
            print(f"[dry-run] create override stub {stub}")
            continue
        atomic_write_text(stub, "")
        print(f"Created override stub {stub}")


def display_defaults(drm: Path = Path("/sys/class/drm")) -> str:
    connectors = set()
    for status in drm.glob("card*-*/status"):
        match = re.fullmatch(r"card[0-9]+-([A-Za-z0-9-]+)", status.parent.name)
        if match:
            connectors.add(match[1])
    return "".join(f'output "{name}" {{ scale 1; }}\n' for name in sorted(connectors))


def cmd_apply(args: list[str]) -> int:
    remaining, dry_run = split_dry_run(args)
    if remaining:
        print("Usage: veyra apply [--dry-run]", file=sys.stderr)
        return 1

    xdg_home = xdg_config_home()
    if not dry_run:
        sync_input_settings()
        sync_shortcuts()
    for repo_rel, xdg_rel in DESKTOP_DEPLOY_FILES:
        source = REPO_ROOT / repo_rel
        if not source.is_file():
            print(f"Missing source config: {source}", file=sys.stderr)
            return 1
        deploy_file(source, xdg_home / xdg_rel, dry_run=dry_run)

    deploy_shell_dir(REPO_ROOT / "shell", xdg_home / "quickshell" / "veyra", dry_run=dry_run)
    ensure_override_stubs(dry_run=dry_run)
    defaults = user_config_dir() / "niri-displays.kdl"
    if dry_run:
        print(f"[dry-run] generate {defaults}")
    else:
        atomic_write_text(defaults, display_defaults())
    rc = sync_agents_hub(dry_run=dry_run)
    if rc != 0:
        return rc

    if dry_run:
        print("[dry-run] sync theme fragments")
        return 0

    for path in sync_theme_files():
        print(f"Synced {path}")
    return 0
