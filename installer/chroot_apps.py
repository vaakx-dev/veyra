from __future__ import annotations

import os
import shlex
from pathlib import Path
from typing import Any

from installer.pacman import (
    _configure_target_pacman_conf,
    _ensure_mirrorlist,
    _missing_pacman_packages,
    _run_pacman_with_retry,
    selected_packages,
)
from installer.runner import ProgressCallback, _emit, _run_logged

OPT_IN_APP_TIMEOUT_SECONDS = 600


def _run_as_chroot_user(
    mount_root: str,
    username: str,
    command: str,
    progress_cb: ProgressCallback | None,
    timeout: float,
) -> None:
    _run_logged(
        ["arch-chroot", mount_root, "su", "-s", "/bin/sh", "-", username, "-c", command],
        progress_cb=progress_cb,
        timeout=timeout,
    )


def _install_pacman_opt_in_apps(
    mount_root: str,
    selected_apps: list[dict[str, Any]],
    progress_cb: ProgressCallback | None,
    timeout: float,
) -> None:
    needed_pkgs = selected_packages(selected_apps)
    if not needed_pkgs:
        return
    missing_pkgs = _missing_pacman_packages(mount_root, needed_pkgs)
    if not missing_pkgs:
        _emit(
            progress_cb,
            {"type": "log", "line": f"Pacman opt-in packages already installed: {', '.join(needed_pkgs)}"},
        )
        return

    _ensure_mirrorlist(
        mirrorlist_path=Path(mount_root) / "etc" / "pacman.d" / "mirrorlist",
        progress_cb=progress_cb,
    )
    _emit(progress_cb, {"type": "log", "line": f"Installing pacman packages: {', '.join(missing_pkgs)}"})
    try:
        _run_pacman_with_retry(mount_root, missing_pkgs, progress_cb=progress_cb, timeout=timeout)
    except RuntimeError as exc:
        _emit(progress_cb, {"type": "warn", "message": f"Failed to install pacman opt-in apps: {exc}"})


def _install_npm_opt_in_apps(
    mount_root: str,
    npm_apps: list[dict[str, Any]],
    progress_cb: ProgressCallback | None,
    timeout: float,
) -> None:
    if not npm_apps:
        return
    npm_pkgs = [str(app["package"]) for app in npm_apps]
    _emit(progress_cb, {"type": "log", "line": f"Installing npm apps: {', '.join(npm_pkgs)}"})
    try:
        _run_logged(
            [
                "arch-chroot",
                mount_root,
                "npm",
                "install",
                "-g",
                "--no-audit",
                "--no-fund",
                "--prefer-offline",
                "--loglevel=error",
                *npm_pkgs,
            ],
            progress_cb=progress_cb,
            timeout=timeout,
        )
    except RuntimeError as exc:
        _emit(progress_cb, {"type": "warn", "message": f"Failed to install npm opt-in apps: {exc}"})


def _install_script_opt_in_apps(
    mount_root: str,
    username: str,
    script_apps: list[dict[str, Any]],
    progress_cb: ProgressCallback | None,
    timeout: float,
) -> None:
    for app in script_apps:
        _emit(progress_cb, {"type": "log", "line": f"Installing script app: {app['name']}..."})
        try:
            _run_as_chroot_user(mount_root, username, str(app["command"]), progress_cb, timeout)
        except RuntimeError as exc:
            _emit(progress_cb, {"type": "warn", "message": f"Failed to install {app['name']}: {exc}"})


def _install_aur_opt_in_apps(
    mount_root: str,
    username: str,
    aur_apps: list[dict[str, Any]],
    progress_cb: ProgressCallback | None,
    timeout: float,
) -> None:
    if not aur_apps:
        return
    if not (Path(mount_root) / "usr" / "bin" / "yay").is_file():
        _emit(
            progress_cb,
            {"type": "warn", "message": "yay is not installed in target system; skipping AUR opt-in apps."},
        )
        return

    nopasswd_path = Path(mount_root) / "etc" / "sudoers.d" / "99-veyra-install-nopasswd"
    try:
        nopasswd_path.parent.mkdir(parents=True, exist_ok=True)
        nopasswd_path.write_text(f"{username} ALL=(ALL:ALL) NOPASSWD: ALL\n", encoding="utf-8")
        os.chmod(nopasswd_path, 0o440)
        for app in aur_apps:
            pkg = str(app["package"])
            _emit(progress_cb, {"type": "log", "line": f"Installing AUR app: {app['name']} ({pkg})..."})
            yay_cmd = (
                "PKGEXT='.pkg.tar' yay -S --needed --noconfirm "
                "--answerdiff None --answerclean None --answeredit None --answerupgrade None "
                f"--removemake {shlex.quote(pkg)}"
            )
            try:
                _run_as_chroot_user(mount_root, username, yay_cmd, progress_cb, timeout)
            except RuntimeError as exc:
                db_lock = Path(mount_root) / "var" / "lib" / "pacman" / "db.lck"
                if "timed out" in str(exc) and db_lock.exists():
                    db_lock.unlink()
                _emit(progress_cb, {"type": "warn", "message": f"Failed to install {app['name']} ({pkg}): {exc}"})
    finally:
        if nopasswd_path.exists():
            if os.name == "nt":
                os.chmod(nopasswd_path, 0o600)
            nopasswd_path.unlink()


def _install_opt_in_apps_in_chroot(
    mount_root: str,
    username: str,
    selected_apps: list[dict[str, Any]],
    progress_cb: ProgressCallback | None = None,
    timeout: float = OPT_IN_APP_TIMEOUT_SECONDS,
) -> None:
    if not selected_apps:
        return

    npm_apps = [app for app in selected_apps if app.get("method") == "npm" and app.get("package")]
    script_apps = [app for app in selected_apps if app.get("method") == "script" and app.get("command")]
    aur_apps = [app for app in selected_apps if app.get("method") == "aur" and app.get("package")]

    _configure_target_pacman_conf(mount_root)
    _install_pacman_opt_in_apps(mount_root, selected_apps, progress_cb, timeout)
    _install_npm_opt_in_apps(mount_root, npm_apps, progress_cb, timeout)
    _install_script_opt_in_apps(mount_root, username, script_apps, progress_cb, timeout)
    _install_aur_opt_in_apps(mount_root, username, aur_apps, progress_cb, timeout)
