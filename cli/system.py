from __future__ import annotations

import ctypes
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from cli.agents import sync_agents_hub
from cli.config import sync_input_settings
from cli.paths import (
    CATALOG_PATH,
    DEFAULT_CONFIG_DIR,
    PACKAGES_PATH,
    REPO_ROOT,
    atomic_write_text,
    backup_path_for,
    format_command,
    load_json,
    split_dry_run,
    user_config_dir,
    xdg_config_home,
)
from cli.theme import GENERATED_THEME_FILES, sync_theme_files

DESKTOP_DEPLOY_FILES: tuple[tuple[str, str], ...] = (
    ("desktop/niri/config.kdl", "niri/config.kdl"),
    ("desktop/ghostty/config", "ghostty/config"),
    ("desktop/fish/config.fish", "fish/config.fish"),
    ("desktop/micro/settings.json", "micro/settings.json"),
)

USER_OVERRIDE_STUBS: tuple[str, ...] = ("niri.kdl", "ghostty.conf", "fish.fish", "niri-display-settings.kdl")

DOCTOR_BINARIES: tuple[str, ...] = (
    "niri",
    "qs",
    "quickshell",
    "ghostty",
    "fish",
    "micro",
    "snapper",
    "limine",
    "pacman",
    "paru",
    "yay",
    "npm",
)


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
        # Keep a development checkout's theme defaults and commands together.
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
    # Include disconnected ports too, so plugging in a screen needs no restart.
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
        from cli.desktop import sync_shortcuts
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
            capture_output=True, text=True, timeout=5, check=False,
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
    # Keep the original argv and exit status. Only the session agent handles authentication.
    os.execv("/usr/bin/pkexec", ["pkexec", "--disable-internal-agent", *args])


def cmd_lock(args: list[str]) -> int:
    if args:
        print("Usage: veyra lock", file=sys.stderr)
        return 1
    if not shutil.which("qs"):
        print("Error: 'qs' (Quickshell) not found in PATH.", file=sys.stderr)
        return 1
    proc = subprocess.run(["qs", "-c", "veyra", "ipc", "call", "lock", "lock"], check=False)
    return proc.returncode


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


def check_quickshell_qt() -> None:
    binary = shutil.which("qs") or shutil.which("quickshell")
    if not binary:
        return
    try:
        result = subprocess.run(
            [binary, "-v", "--version"], capture_output=True, text=True,
            errors="replace", timeout=5, check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        print("  [warn] Could not query Quickshell's Qt version")
        return
    match = re.search(r"^Qt:\s*([\d.]+)\s+\(built against ([\d.]+)\)",
                      result.stdout + "\n" + result.stderr, re.MULTILINE)
    if result.returncode or not match:
        print("  [warn] Could not determine Quickshell's Qt version")
        return
    runtime, built = match.groups()
    if runtime == built:
        print(f"  [ok]   Quickshell matches Qt {runtime}")
    else:
        print(f"  [warn] Quickshell built against Qt {built}, running Qt {runtime}. "
              "Update or rebuild Quickshell.")


def cmd_doctor(args: list[str]) -> int:
    if args:
        print("Usage: veyra doctor", file=sys.stderr)
        return 1

    ok = True
    print("Veyra Doctor\n")

    print("Repo JSON defaults:")
    for label, path in (
        ("theme.json", DEFAULT_CONFIG_DIR / "theme.json"),
        ("config.json", DEFAULT_CONFIG_DIR / "config.json"),
        ("catalog.json", CATALOG_PATH),
        ("micro/settings.json", REPO_ROOT / "desktop" / "micro" / "settings.json"),
    ):
        try:
            load_json(path)
            print(f"  [ok]   {label} ({path})")
        except Exception as exc:
            print(f"  [fail] {label}: {exc}")
            ok = False

    print("\nRepo files:")
    for repo_rel, _ in DESKTOP_DEPLOY_FILES:
        path = REPO_ROOT / repo_rel
        if path.is_file():
            print(f"  [ok]   {repo_rel}")
        else:
            print(f"  [fail] {repo_rel} missing ({path})")
            ok = False

    if PACKAGES_PATH.is_file():
        pkgs = [
            line.strip()
            for line in PACKAGES_PATH.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.strip().startswith("#")
        ]
        print(f"  [ok]   base/packages.txt ({len(pkgs)} packages)")
    else:
        print(f"  [fail] base/packages.txt missing ({PACKAGES_PATH})")
        ok = False

    print("\nUser overrides:")
    target_dir = user_config_dir()
    for filename in ("theme.json", "config.json"):
        user_file = target_dir / filename
        if not user_file.is_file():
            print(f"  [ok]   {filename} (using defaults)")
            continue
        try:
            load_json(user_file)
            print(f"  [ok]   {filename} ({user_file})")
        except Exception as exc:
            print(f"  [fail] {filename} ({user_file}): {exc}")
            ok = False

    print("\nGenerated theme fragments:")
    for fragment in GENERATED_THEME_FILES:
        frag_path = target_dir / fragment
        if frag_path.is_file():
            print(f"  [ok]   {fragment} ({frag_path})")
        else:
            print(f"  [warn] {fragment} not generated yet (run 'veyra theme sync')")

    print("\nRuntime binaries:")
    for binary in DOCTOR_BINARIES:
        found = shutil.which(binary)
        tag = "[ok]  " if found else "[miss]"
        suffix = f" ({found})" if found else ""
        print(f"  {tag} {binary}{suffix}")
    check_quickshell_qt()

    return 0 if ok else 1
