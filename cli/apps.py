from __future__ import annotations

import os
import shutil
import subprocess
import sys
from typing import Any

from cli.paths import CATALOG_PATH, format_command, load_json, split_dry_run, user_home


def find_app_binary(candidate: str) -> str | None:
    found = shutil.which(candidate)
    if found:
        return found
    local_bin = user_home() / ".local" / "bin" / candidate
    if local_bin.is_file() and os.access(local_bin, os.X_OK):
        return str(local_bin)
    return None


def detect_aur_helper() -> str | None:
    for candidate in ("paru", "yay"):
        if shutil.which(candidate):
            return candidate
    return None


def is_pacman_installed(package: str) -> bool:
    if not shutil.which("pacman"):
        return False
    proc = subprocess.run(
        ["pacman", "-Q", package],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    return proc.returncode == 0


def app_status(app: dict[str, Any]) -> str:
    method = app.get("method")
    binary = app.get("binary")
    binaries = [binary] if isinstance(binary, str) else list(binary or [])
    if method == "placeholder":
        return "installed" if any(find_app_binary(c) for c in binaries) else "placeholder"
    if method == "pacman" and app.get("dependencies"):
        packages = [app["package"], *app["dependencies"]]
        return "installed" if all(is_pacman_installed(pkg) for pkg in packages) else "available"
    if any(find_app_binary(c) for c in (*binaries, app["id"])):
        return "installed"
    package = app.get("package")
    if method in ("pacman", "aur") and package and is_pacman_installed(package):
        return "installed"
    return "available"


def _package_cmd(prefix: list[str], package: str, action: str, dependencies: list[str] | None = None) -> list[str]:
    if action == "install":
        return [*prefix, "-S", "--needed", package, *(dependencies or [])]
    return [*prefix, "-Rns", package]


def build_app_command(
    app: dict[str, Any],
    action: str,
    *,
    dry_run: bool,
) -> tuple[list[str] | None, str | None, int]:
    method = app.get("method")
    if method == "placeholder":
        return None, f"{app['name']} ({app['id']}) is not available yet: {app['description']}", 2

    package = app.get("package")
    if method == "pacman":
        if not package:
            return None, f"Missing package name for {app['id']}", 1
        return _package_cmd(["sudo", "pacman"], package, action, app.get("dependencies")), None, 0

    if method == "aur":
        if not package:
            return None, f"Missing package name for {app['id']}", 1
        helper = detect_aur_helper() or ("paru" if dry_run else None)
        if not helper:
            return None, "No AUR helper found in PATH (install paru or yay).", 1
        return _package_cmd([helper], package, action), None, 0

    if method == "npm":
        if not package:
            return None, f"Missing npm package name for {app['id']}", 1
        subcmd = "install" if action == "install" else "uninstall"
        return ["npm", subcmd, "-g", package], None, 0

    if method == "script":
        if action == "remove":
            return None, f"Script-installed app '{app['id']}' must be removed manually.", 1
        command = app.get("command")
        if not command:
            return None, f"Missing script command for {app['id']}", 1
        return ["sh", "-c", command], None, 0

    return None, f"Unsupported install method: {method}", 1


def _apps_list(apps: list[dict[str, Any]], rest: list[str]) -> int:
    installed_only = False
    category_filter: str | None = None
    for token in rest:
        if token == "--installed":
            installed_only = True
        elif not token.startswith("-"):
            category_filter = token
        else:
            print(f"Unknown option: {token}", file=sys.stderr)
            return 1

    for app in apps:
        if category_filter and app.get("category") != category_filter:
            continue
        status = app_status(app)
        if installed_only and status != "installed":
            continue
        print(
            f"{app['id']:<14} {app['category']:<14} {app['method']:<12} "
            f"{status:<12} {app['description']}"
        )
    return 0


def _apps_info(apps_by_id: dict[str, dict[str, Any]], rest: list[str]) -> int:
    if not rest:
        print("Usage: veyra apps info <app-id>", file=sys.stderr)
        return 1
    app = apps_by_id.get(rest[0])
    if not app:
        print(f"Unknown app: {rest[0]}", file=sys.stderr)
        return 1
    print(f"ID:          {app['id']}")
    print(f"Name:        {app['name']}")
    print(f"Category:    {app['category']}")
    print(f"Method:      {app['method']}")
    print(f"Status:      {app_status(app)}")
    for label, field in (("Package:", "package"), ("Binary:", "binary"), ("Command:", "command")):
        if app.get(field):
            print(f"{label:<13}{app[field]}")
    print(f"Description: {app['description']}")
    if app.get("notes"):
        print(f"Notes:       {app['notes']}")
    return 0


def _apps_install_or_remove(apps_by_id: dict[str, dict[str, Any]], action: str, rest: list[str]) -> int:
    app_ids, dry_run = split_dry_run(rest)
    if not app_ids:
        print(f"Usage: veyra apps {action} <app-id...> [--dry-run]", file=sys.stderr)
        return 1

    planned: list[tuple[dict[str, Any], list[str]]] = []
    for app_id in app_ids:
        app = apps_by_id.get(app_id)
        if not app:
            print(f"Unknown app: {app_id}", file=sys.stderr)
            return 1
        cmd, err, code = build_app_command(app, action, dry_run=dry_run)
        if err or not cmd:
            print(err or f"Unable to {action} {app_id}", file=sys.stderr)
            return code
        planned.append((app, cmd))

    for app, cmd in planned:
        if dry_run:
            print(format_command(cmd))
            continue
        print(f"Running: {format_command(cmd)}")
        proc = subprocess.run(cmd, check=False)
        if proc.returncode != 0:
            return proc.returncode
        if action == "install" and app.get("notes"):
            print(f"Note ({app['id']}): {app['notes']}")
    return 0


def cmd_apps(args: list[str]) -> int:
    catalog = load_json(CATALOG_PATH)
    apps: list[dict[str, Any]] = catalog.get("apps", [])
    apps_by_id = {app["id"]: app for app in apps}
    action = args[0] if args else "list"
    rest = args[1:] if args else []

    if action == "list":
        return _apps_list(apps, rest)
    if action == "info":
        return _apps_info(apps_by_id, rest)
    if action in ("install", "remove"):
        return _apps_install_or_remove(apps_by_id, action, rest)

    print(
        "Usage: veyra apps [list [--installed] [category] | info <id> | "
        "install <id...> [--dry-run] | remove <id...> [--dry-run]]",
        file=sys.stderr,
    )
    return 1
