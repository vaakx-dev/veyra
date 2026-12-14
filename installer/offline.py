from __future__ import annotations

import socket
from pathlib import Path

from installer.hardware import HardwareProfile
from installer.offline_unpack import (
    DEFAULT_LINUX_PRESET,
    LIVE_BOOTMNT_ROOT,
    LIVE_COPYTORAM_SFS,
    LIVE_SQUASHFS_REL,
    UNPACK_POLL_INTERVAL_SECONDS,
    UNPACK_PROGRESS_END,
    UNPACK_PROGRESS_START,
    _cleanup_live_iso_files,
    _compute_unpack_progress,
    _copy_host_pacman_keyring,
    _ensure_target_kernel_and_ucode as _ensure_target_kernel_and_ucode_impl,
    _estimate_unpacked_bytes,
    _find_live_squashfs as _find_live_squashfs_impl,
    _get_mount_used_bytes,
    _run_unsquashfs_with_progress as _run_unsquashfs_with_progress_impl,
)
from installer.pacman import (
    _configure_target_pacman_conf,
    _ensure_mirrorlist,
    _missing_pacman_packages,
    _run_pacman_with_retry,
)
from installer.runner import ProgressCallback, _emit, _run_logged

NETWORK_PROBE_TARGETS: tuple[tuple[str, int], ...] = (
    ("geo.mirror.pkgbuild.com", 443),
    ("archlinux.org", 443),
)
HARDWARE_PACMAN_TIMEOUT_SECONDS = 600

__all__ = [
    "DEFAULT_LINUX_PRESET",
    "HARDWARE_PACMAN_TIMEOUT_SECONDS",
    "LIVE_BOOTMNT_ROOT",
    "LIVE_COPYTORAM_SFS",
    "LIVE_SQUASHFS_REL",
    "NETWORK_PROBE_TARGETS",
    "UNPACK_POLL_INTERVAL_SECONDS",
    "UNPACK_PROGRESS_END",
    "UNPACK_PROGRESS_START",
    "_cleanup_live_iso_files",
    "_compute_unpack_progress",
    "_copy_host_pacman_keyring",
    "_ensure_target_kernel_and_ucode",
    "_estimate_unpacked_bytes",
    "_find_live_squashfs",
    "_get_mount_used_bytes",
    "_install_base_system_offline",
    "_is_network_reachable",
    "_prepare_hardware_install_packages",
    "_run_unsquashfs_with_progress",
]


def _find_live_squashfs(
    bootmnt_root: Path | None = None,
    copytoram_sfs: Path | None = None,
) -> Path | None:
    return _find_live_squashfs_impl(
        bootmnt_root=bootmnt_root,
        copytoram_sfs=copytoram_sfs,
        default_bootmnt_root=LIVE_BOOTMNT_ROOT,
    )


def _run_unsquashfs_with_progress(
    mount_root: str,
    sfs_path: Path,
    progress_cb: ProgressCallback | None = None,
    poll_interval: float = UNPACK_POLL_INTERVAL_SECONDS,
) -> None:
    _run_unsquashfs_with_progress_impl(
        mount_root,
        sfs_path,
        progress_cb=progress_cb,
        poll_interval=poll_interval,
        get_used_bytes=_get_mount_used_bytes,
        estimate_bytes=_estimate_unpacked_bytes,
        run_logged=_run_logged,
    )


def _ensure_target_kernel_and_ucode(
    mount_root: str,
    sfs_path: Path,
    progress_cb: ProgressCallback | None = None,
) -> None:
    _ensure_target_kernel_and_ucode_impl(
        mount_root,
        sfs_path,
        progress_cb=progress_cb,
        bootmnt_root=LIVE_BOOTMNT_ROOT,
    )


def _is_network_reachable(
    timeout: float = 3.0,
    targets: tuple[tuple[str, int], ...] = NETWORK_PROBE_TARGETS,
) -> bool:
    for host, port in targets:
        try:
            with socket.create_connection((host, port), timeout=timeout):
                return True
        except OSError:
            continue
    return False


def _prepare_hardware_install_packages(missing_hw: list[str]) -> list[str]:
    packages = list(missing_hw)
    if ("nvidia-dkms" in packages or "linux-headers" in packages) and "linux" not in packages:
        packages.insert(0, "linux")
    return packages


def _ensure_target_keyring(mount_root: str, progress_cb: ProgressCallback | None) -> None:
    target_pubring = Path(mount_root) / "etc" / "pacman.d" / "gnupg" / "pubring.gpg"
    if not target_pubring.is_file():
        _run_logged(["arch-chroot", mount_root, "pacman-key", "--init"], progress_cb=progress_cb)
        _run_logged(["arch-chroot", mount_root, "pacman-key", "--populate", "archlinux"], progress_cb=progress_cb)


def _install_missing_hardware_packages(
    mount_root: str,
    missing_hw: list[str],
    progress_cb: ProgressCallback | None,
) -> bool:
    if not missing_hw:
        return True
    install_pkgs = _prepare_hardware_install_packages(missing_hw)
    _emit(progress_cb, {"type": "log", "line": f"Installing hardware packages: {', '.join(install_pkgs)}"})
    try:
        _run_pacman_with_retry(
            mount_root,
            install_pkgs,
            progress_cb=progress_cb,
            timeout=HARDWARE_PACMAN_TIMEOUT_SECONDS,
        )
        return True
    except RuntimeError as exc:
        _emit(
            progress_cb,
            {"type": "warn", "message": f"Optional hardware package install failed ({', '.join(install_pkgs)}): {exc}"},
        )
        return False


def _reinstall_missing_microcode(
    mount_root: str,
    hw: HardwareProfile,
    progress_cb: ProgressCallback | None,
) -> None:
    if not (hw.microcode_package and hw.microcode_image):
        return
    if (Path(mount_root) / "boot" / hw.microcode_image).is_file():
        return
    _emit(
        progress_cb,
        {"type": "log", "line": f"Reinstalling microcode package to populate /boot/{hw.microcode_image}: {hw.microcode_package}"},
    )
    try:
        _run_pacman_with_retry(
            mount_root,
            [hw.microcode_package],
            progress_cb=progress_cb,
            timeout=HARDWARE_PACMAN_TIMEOUT_SECONDS,
            needed=False,
        )
    except RuntimeError as exc:
        _emit(
            progress_cb,
            {"type": "warn", "message": f"Microcode package reinstall failed ({hw.microcode_package}): {exc}"},
        )


def _install_base_system_offline(
    mount_root: str,
    sfs_path: Path,
    hw: HardwareProfile,
    progress_cb: ProgressCallback | None = None,
) -> None:
    _emit(progress_cb, {"type": "log", "line": f"Unpacking offline system image: {sfs_path}"})
    _run_unsquashfs_with_progress(mount_root, sfs_path, progress_cb=progress_cb)
    _cleanup_live_iso_files(mount_root)
    _ensure_target_kernel_and_ucode(mount_root, sfs_path, progress_cb=progress_cb)
    _configure_target_pacman_conf(mount_root)
    _copy_host_pacman_keyring(mount_root, progress_cb=progress_cb)

    missing_hw = _missing_pacman_packages(mount_root, list(hw.packages)) if hw.packages else []
    ucode_missing_on_boot = bool(
        hw.microcode_package
        and hw.microcode_image
        and not (Path(mount_root) / "boot" / hw.microcode_image).is_file()
    )

    if not missing_hw and not ucode_missing_on_boot:
        return

    if not _is_network_reachable():
        skipped = list(missing_hw)
        if ucode_missing_on_boot and hw.microcode_package and hw.microcode_package not in skipped:
            skipped.append(hw.microcode_package)
        _emit(
            progress_cb,
            {"type": "log", "line": f"Offline install detected; skipping online hardware packages: {', '.join(skipped)}"},
        )
        return

    _ensure_mirrorlist(
        mirrorlist_path=Path(mount_root) / "etc" / "pacman.d" / "mirrorlist",
        progress_cb=progress_cb,
    )
    _ensure_target_keyring(mount_root, progress_cb)
    if _install_missing_hardware_packages(mount_root, missing_hw, progress_cb) and ucode_missing_on_boot:
        _reinstall_missing_microcode(mount_root, hw, progress_cb)
