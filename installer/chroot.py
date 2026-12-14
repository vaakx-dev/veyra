from __future__ import annotations

import os
import shutil
import subprocess
import time
from pathlib import Path

from installer.chroot_apps import (
    OPT_IN_APP_TIMEOUT_SECONDS,
    _install_opt_in_apps_in_chroot,
)
from installer.chroot_config import (
    add_mkinitcpio_modules,
    configure_mkinitcpio_fast_compression,
    enable_locale_in_gen,
    render_greetd_config,
    render_greetd_pam_config,
    render_greetd_service_dropin,
    render_greeter_niri_config,
    strip_fstab_subvolid,
)
from installer.runner import ProgressCallback, _emit

LIVE_NM_CONNECTIONS_DIR = Path("/etc/NetworkManager/system-connections")

__all__ = [
    "LIVE_NM_CONNECTIONS_DIR",
    "OPT_IN_APP_TIMEOUT_SECONDS",
    "_cleanup_mount",
    "_install_opt_in_apps_in_chroot",
    "add_mkinitcpio_modules",
    "configure_mkinitcpio_fast_compression",
    "enable_locale_in_gen",
    "persist_live_nm_connections",
    "render_greetd_config",
    "render_greetd_pam_config",
    "render_greetd_service_dropin",
    "render_greeter_niri_config",
    "set_chroot_passwords",
    "strip_fstab_subvolid",
]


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
        _emit(progress_cb, {"type": "warn", "message": f"Failed to read live NetworkManager connections: {exc}"})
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
            {"type": "log", "line": f"Persisted {len(copied)} NetworkManager connection(s) to target system"},
        )
    return copied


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
