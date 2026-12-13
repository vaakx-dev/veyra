from __future__ import annotations

import os
import re
import shlex
import shutil
import subprocess
import time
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
LIVE_NM_CONNECTIONS_DIR = Path("/etc/NetworkManager/system-connections")


def persist_live_nm_connections(
    mount_root: str,
    source_dir: Path | None = None,
    progress_cb: ProgressCallback | None = None,
) -> list[str]:
    src = LIVE_NM_CONNECTIONS_DIR if source_dir is None else source_dir
    if not src.is_dir():
        return []
    try:
        entries = [
            entry
            for entry in sorted(src.iterdir(), key=lambda p: p.name)
            if entry.is_file() and not entry.is_symlink()
        ]
    except OSError as exc:
        _emit(
            progress_cb,
            {"type": "warn", "message": f"Failed to read live NetworkManager connections: {exc}"},
        )
        return []

    if not entries:
        return []

    dst_dir = Path(mount_root) / "etc" / "NetworkManager" / "system-connections"
    dst_dir.mkdir(parents=True, exist_ok=True)

    copied: list[str] = []
    geteuid = getattr(os, "geteuid", None)
    chown = getattr(os, "chown", None)
    is_root = callable(geteuid) and geteuid() == 0

    for entry in entries:
        dst_file = dst_dir / entry.name
        try:
            shutil.copyfile(entry, dst_file)
            os.chmod(dst_file, 0o600)
            if is_root and callable(chown):
                try:
                    chown(dst_file, 0, 0)
                except OSError:
                    pass
            copied.append(entry.name)
        except OSError as exc:
            _emit(
                progress_cb,
                {"type": "warn", "message": f"Failed to persist NetworkManager connection {entry.name}: {exc}"},
            )

    if copied:
        _emit(
            progress_cb,
            {
                "type": "log",
                "line": f"Persisted {len(copied)} NetworkManager connection(s) to target system",
            },
        )
    return copied


def render_greetd_config() -> str:
    return (
        "[terminal]\n"
        "vt = 1\n"
        "\n"
        "[default_session]\n"
        "command = \"sh -c 'exec niri -c /etc/greetd/niri.kdl -- quickshell -p /opt/veyra/shell/Greeter.qml >/dev/null 2>&1'\"\n"
        'user = "greeter"\n'
    )


def render_greetd_pam_config() -> str:
    return (
        "auth       include      system-local-login\n"
        "auth       optional     pam_gnome_keyring.so\n"
        "account    include      system-local-login\n"
        "password   include      system-local-login\n"
        "session    include      system-local-login\n"
        "session    optional     pam_gnome_keyring.so auto_start\n"
    )


def render_greetd_service_dropin() -> str:
    return (
        "[Unit]\n"
        "Conflicts=getty@tty1.service\n"
        "\n"
        "[Service]\n"
        "StandardOutput=null\n"
        "StandardError=journal\n"
        "TTYReset=no\n"
        "TTYVHangup=no\n"
        "TTYVTDisallocate=no\n"
    )


def render_greeter_niri_config() -> str:
    return (
        "layout {\n"
        "    gaps 0\n"
        '    background-color "#09090b"\n'
        "    focus-ring { off; }\n"
        "    border { off; }\n"
        "}\n"
        "prefer-no-csd\n"
        "hotkey-overlay { skip-at-startup; }\n"
        "environment {\n"
        '    XDG_CURRENT_DESKTOP "niri"\n'
        '    XDG_SESSION_TYPE "wayland"\n'
        '    QT_QPA_PLATFORM "wayland"\n'
        "}\n"
    )


def strip_fstab_subvolid(fstab_text: str) -> str:
    cleaned = re.sub(r"subvolid=[^,\s]+,", "", fstab_text)
    cleaned = re.sub(r",subvolid=[^,\s]+", "", cleaned)
    return cleaned


def enable_locale_in_gen(locale_gen_text: str, locale: str) -> str:
    pattern = re.compile(rf"^#\s*({re.escape(locale)}(?:\s+.*)?)$")
    active_pattern = re.compile(rf"^{re.escape(locale)}(?:\s+.*)?$")
    lines_out: list[str] = []
    found = False

    for line in locale_gen_text.splitlines():
        stripped = line.strip()
        if active_pattern.match(stripped):
            found = True
            lines_out.append(line)
            continue
        match = pattern.match(stripped)
        if match:
            found = True
            lines_out.append(match.group(1))
            continue
        lines_out.append(line)

    if not found:
        suffix = "" if " " in locale.strip() else " UTF-8"
        lines_out.append(f"{locale.strip()}{suffix}")

    return "\n".join(lines_out) + "\n"


def configure_mkinitcpio_fast_compression(mkinitcpio_text: str) -> str:
    lines = mkinitcpio_text.splitlines()
    out: list[str] = []
    set_comp = False
    set_opts = False
    for line in lines:
        if re.match(r"^\s*#?\s*COMPRESSION\s*=", line):
            if not set_comp:
                out.append('COMPRESSION="zstd"')
                set_comp = True
            continue
        if re.match(r"^\s*#?\s*COMPRESSION_OPTIONS\s*=", line):
            if not set_opts:
                out.append("COMPRESSION_OPTIONS=(-T0 --fast)")
                set_opts = True
            continue
        out.append(line)

    if not set_comp:
        out.append('COMPRESSION="zstd"')
    if not set_opts:
        out.append("COMPRESSION_OPTIONS=(-T0 --fast)")
    return "\n".join(out) + "\n"


def add_mkinitcpio_modules(mkinitcpio_text: str, modules: tuple[str, ...]) -> str:
    if not modules:
        return mkinitcpio_text
    pattern = re.compile(r"^MODULES=\(([^)]*)\)", re.MULTILINE)
    match = pattern.search(mkinitcpio_text)
    if not match:
        suffix = "" if mkinitcpio_text.endswith("\n") or not mkinitcpio_text else "\n"
        return f"{mkinitcpio_text}{suffix}MODULES=({' '.join(modules)})\n"

    existing = match.group(1).split()
    merged = list(existing)
    for mod in modules:
        if mod not in merged:
            merged.append(mod)
    replacement = f"MODULES=({' '.join(merged)})"
    return mkinitcpio_text[: match.start()] + replacement + mkinitcpio_text[match.end() :]


def set_chroot_passwords(mount_root: str, username: str, password: str) -> None:
    if not password:
        return
    payload = f"{username}:{password}\nroot:{password}\n"
    subprocess.run(
        ["arch-chroot", mount_root, "chpasswd"],
        input=payload,
        text=True,
        check=True,
    )


def _cleanup_mount(mount_root: str) -> None:
    try:
        subprocess.run(
            ["gpgconf", "--homedir", f"{mount_root}/etc/pacman.d/gnupg", "--kill", "gpg-agent"],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except FileNotFoundError:
        pass
    subprocess.run(["sync"], check=False)
    proc = subprocess.run(["umount", "-R", mount_root], check=False)
    if proc.returncode != 0:
        time.sleep(1)
        subprocess.run(["umount", "-R", mount_root], check=False)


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

    needed_pacman_pkgs = selected_packages(selected_apps)
    if needed_pacman_pkgs:
        missing_pkgs = _missing_pacman_packages(mount_root, needed_pacman_pkgs)
        if missing_pkgs:
            _ensure_mirrorlist(
                mirrorlist_path=Path(mount_root) / "etc" / "pacman.d" / "mirrorlist",
                progress_cb=progress_cb,
            )
            _emit(
                progress_cb,
                {"type": "log", "line": f"Installing pacman packages: {', '.join(missing_pkgs)}"},
            )
            try:
                _run_pacman_with_retry(
                    mount_root,
                    missing_pkgs,
                    progress_cb=progress_cb,
                    timeout=timeout,
                )
            except RuntimeError as exc:
                _emit(progress_cb, {"type": "warn", "message": f"Failed to install pacman opt-in apps: {exc}"})
        else:
            _emit(
                progress_cb,
                {"type": "log", "line": f"Pacman opt-in packages already installed: {', '.join(needed_pacman_pkgs)}"},
            )

    if npm_apps:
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

    for app in script_apps:
        command = str(app["command"])
        _emit(progress_cb, {"type": "log", "line": f"Installing script app: {app['name']}..."})
        try:
            _run_logged(
                [
                    "arch-chroot",
                    mount_root,
                    "su",
                    "-s",
                    "/bin/sh",
                    "-",
                    username,
                    "-c",
                    command,
                ],
                progress_cb=progress_cb,
                timeout=timeout,
            )
        except RuntimeError as exc:
            _emit(
                progress_cb,
                {
                    "type": "warn",
                    "message": f"Failed to install {app['name']}: {exc}",
                },
            )

    if aur_apps:
        yay_bin = Path(mount_root) / "usr" / "bin" / "yay"
        if not yay_bin.is_file():
            _emit(
                progress_cb,
                {
                    "type": "warn",
                    "message": "yay is not installed in target system; skipping AUR opt-in apps.",
                },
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
                    _run_logged(
                        [
                            "arch-chroot",
                            mount_root,
                            "su",
                            "-s",
                            "/bin/sh",
                            "-",
                            username,
                            "-c",
                            yay_cmd,
                        ],
                        progress_cb=progress_cb,
                        timeout=timeout,
                    )
                except RuntimeError as exc:
                    db_lock = Path(mount_root) / "var" / "lib" / "pacman" / "db.lck"
                    if "timed out" in str(exc) and db_lock.exists():
                        db_lock.unlink()
                    _emit(
                        progress_cb,
                        {
                            "type": "warn",
                            "message": f"Failed to install {app['name']} ({pkg}): {exc}",
                        },
                    )
        finally:
            if nopasswd_path.exists():
                if os.name == "nt":
                    os.chmod(nopasswd_path, 0o600)
                nopasswd_path.unlink()
