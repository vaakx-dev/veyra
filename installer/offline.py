from __future__ import annotations

import os
import re
import shutil
import socket
import subprocess
import threading
from pathlib import Path

from installer.hardware import HardwareProfile
from installer.pacman import (
    _configure_target_pacman_conf,
    _ensure_mirrorlist,
    _missing_pacman_packages,
    _run_pacman_with_retry,
)
from installer.runner import ProgressCallback, _emit, _run_logged

LIVE_BOOTMNT_ROOT = Path("/run/archiso/bootmnt")
LIVE_COPYTORAM_SFS = Path("/run/archiso/copytoram/airootfs.sfs")
LIVE_SQUASHFS_REL = Path("veyra") / "x86_64" / "airootfs.sfs"
NETWORK_PROBE_TARGETS: tuple[tuple[str, int], ...] = (
    ("geo.mirror.pkgbuild.com", 443),
    ("archlinux.org", 443),
)
HARDWARE_PACMAN_TIMEOUT_SECONDS = 600
UNPACK_PROGRESS_START = 19
UNPACK_PROGRESS_END = 24
UNPACK_POLL_INTERVAL_SECONDS = 1.5
DEFAULT_LINUX_PRESET = (
    'ALL_kver="/boot/vmlinuz-linux"\n'
    "PRESETS=('default' 'fallback')\n"
    'default_image="/boot/initramfs-linux.img"\n'
    'fallback_image="/boot/initramfs-linux-fallback.img"\n'
    'fallback_options="-S autodetect"\n'
)


def _find_live_squashfs(
    bootmnt_root: Path | None = None,
    copytoram_sfs: Path | None = None,
) -> Path | None:
    if copytoram_sfs is not None:
        if copytoram_sfs.is_file():
            return copytoram_sfs
    elif bootmnt_root is None and LIVE_COPYTORAM_SFS.is_file():
        return LIVE_COPYTORAM_SFS
    root = LIVE_BOOTMNT_ROOT if bootmnt_root is None else bootmnt_root
    preferred = root / LIVE_SQUASHFS_REL
    if preferred.is_file():
        return preferred
    if root.is_dir():
        for candidate in sorted(root.glob("*/x86_64/airootfs.sfs")):
            if candidate.is_file():
                return candidate
    return None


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


def _get_mount_used_bytes(mount_root: str) -> int | None:
    statvfs = getattr(os, "statvfs", None)
    if statvfs is None:
        return None
    try:
        st = statvfs(mount_root)
        return max(0, (st.f_blocks - st.f_bfree) * st.f_frsize)
    except OSError:
        return None


def _estimate_unpacked_bytes(
    sfs_path: Path,
    superblock_text: str | None = None,
) -> int:
    compressed_bytes = 0
    ratio = 3.0
    text = superblock_text
    if text is None:
        try:
            probe = subprocess.run(
                ["unsquashfs", "-s", str(sfs_path)],
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                check=False,
                timeout=5,
            )
            if probe.returncode == 0:
                text = probe.stdout
        except (OSError, subprocess.SubprocessError):
            text = None
    if text:
        comp_match = re.search(r"Compression\s+(\w+)", text, re.IGNORECASE)
        if comp_match and comp_match.group(1).lower() == "xz":
            ratio = 3.6
        size_match = re.search(
            r"Filesystem size\s+([0-9]+(?:\.[0-9]+)?)\s*Kbytes",
            text,
            re.IGNORECASE,
        )
        if size_match:
            compressed_bytes = int(float(size_match.group(1)) * 1024)
    if compressed_bytes <= 0:
        try:
            compressed_bytes = sfs_path.stat().st_size
        except OSError:
            compressed_bytes = 0
    return max(1, int(compressed_bytes * ratio))


def _compute_unpack_progress(
    unpacked_bytes: int,
    expected_bytes: int,
    start_percent: int = UNPACK_PROGRESS_START,
    end_percent: int = UNPACK_PROGRESS_END,
) -> tuple[int, int]:
    if expected_bytes <= 0 or unpacked_bytes <= 0:
        return 0, start_percent
    fraction = min(0.99, max(0.0, unpacked_bytes / expected_bytes))
    unpack_pct = int(fraction * 100)
    overall_pct = start_percent + int(fraction * (end_percent - start_percent))
    overall_pct = max(start_percent, min(end_percent, overall_pct))
    return unpack_pct, overall_pct


def _run_unsquashfs_with_progress(
    mount_root: str,
    sfs_path: Path,
    progress_cb: ProgressCallback | None = None,
    poll_interval: float = UNPACK_POLL_INTERVAL_SECONDS,
) -> None:
    initial_used = _get_mount_used_bytes(mount_root)
    expected_bytes = _estimate_unpacked_bytes(sfs_path)
    stop_event = threading.Event()
    monitor_thread: threading.Thread | None = None

    if initial_used is not None:
        def _monitor() -> None:
            last_unpack_pct = -1
            last_overall_pct = -1
            while not stop_event.wait(poll_interval):
                current_used = _get_mount_used_bytes(mount_root)
                if current_used is None:
                    continue
                delta = max(0, current_used - initial_used)
                unpack_pct, overall_pct = _compute_unpack_progress(delta, expected_bytes)
                if unpack_pct > last_unpack_pct or overall_pct > last_overall_pct:
                    last_unpack_pct = max(last_unpack_pct, unpack_pct)
                    last_overall_pct = max(last_overall_pct, overall_pct)
                    _emit(progress_cb, {"type": "progress", "percent": last_overall_pct})
                    _emit(
                        progress_cb,
                        {"type": "log", "line": f"Unpacking system image... {last_unpack_pct}%"},
                    )

        monitor_thread = threading.Thread(target=_monitor, daemon=True)
        monitor_thread.start()

    try:
        _run_logged(
            ["unsquashfs", "-f", "-no-progress", "-d", mount_root, "-excludes", str(sfs_path), "boot"],
            progress_cb=progress_cb,
        )
    finally:
        stop_event.set()
        if monitor_thread is not None:
            monitor_thread.join(timeout=2)

    _emit(progress_cb, {"type": "progress", "percent": UNPACK_PROGRESS_END})
    _emit(progress_cb, {"type": "log", "line": "Unpacking system image... 100%"})


def _prepare_hardware_install_packages(missing_hw: list[str]) -> list[str]:
    packages = list(missing_hw)
    if ("nvidia-dkms" in packages or "linux-headers" in packages) and "linux" not in packages:
        packages.insert(0, "linux")
    return packages


def _cleanup_live_iso_files(mount_root: str) -> None:
    root = Path(mount_root)
    rel_paths = (
        "etc/systemd/system/getty@tty1.service.d/autologin.conf",
        "etc/systemd/system/systemd-firstboot.service",
        "etc/systemd/system/pacman-init.service",
        "etc/systemd/system/multi-user.target.wants/pacman-init.service",
        "etc/mkinitcpio.conf.d/archiso.conf",
        "root/.bash_profile",
        "etc/machine-id",
        "etc/hostname",
    )
    for rel in rel_paths:
        target = root / rel
        if target.is_symlink() or target.exists():
            target.unlink(missing_ok=True)
    autologin_dir = root / "etc" / "systemd" / "system" / "getty@tty1.service.d"
    if autologin_dir.is_dir():
        try:
            autologin_dir.rmdir()
        except OSError:
            pass


def _ensure_target_kernel_and_ucode(
    mount_root: str,
    sfs_path: Path,
    progress_cb: ProgressCallback | None = None,
) -> None:
    root = Path(mount_root)
    boot_dir = root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    target_vmlinuz = boot_dir / "vmlinuz-linux"
    if not target_vmlinuz.is_file():
        modules_dir = root / "usr" / "lib" / "modules"
        kernel_src: Path | None = None
        if modules_dir.is_dir():
            for candidate in sorted(modules_dir.glob("*/vmlinuz")):
                if candidate.is_file():
                    kernel_src = candidate
                    break
        if kernel_src is None:
            for fallback_kernel in (
                sfs_path.parent.parent / "boot" / "x86_64" / "vmlinuz-linux",
                LIVE_BOOTMNT_ROOT / "veyra" / "boot" / "x86_64" / "vmlinuz-linux",
            ):
                if fallback_kernel.is_file():
                    kernel_src = fallback_kernel
                    break
        if kernel_src is not None:
            shutil.copy2(kernel_src, target_vmlinuz)
            _emit(progress_cb, {"type": "log", "line": f"Installed kernel image from {kernel_src}"})

    iso_boot_candidates = (
        sfs_path.parent.parent / "boot",
        LIVE_BOOTMNT_ROOT / "veyra" / "boot",
    )
    for ucode_name in ("intel-ucode.img", "amd-ucode.img"):
        dst = boot_dir / ucode_name
        if dst.is_file():
            continue
        for boot_src_dir in iso_boot_candidates:
            src = boot_src_dir / ucode_name
            if src.is_file():
                shutil.copy2(src, dst)
                _emit(progress_cb, {"type": "log", "line": f"Installed microcode image: {ucode_name}"})
                break

    preset_path = root / "etc" / "mkinitcpio.d" / "linux.preset"
    if not preset_path.is_file():
        preset_path.parent.mkdir(parents=True, exist_ok=True)
        preset_path.write_text(DEFAULT_LINUX_PRESET, encoding="utf-8")


def _copy_host_pacman_keyring(
    mount_root: str,
    host_gnupg_dir: Path | None = None,
    progress_cb: ProgressCallback | None = None,
) -> bool:
    src = Path("/etc/pacman.d/gnupg") if host_gnupg_dir is None else host_gnupg_dir
    if not (src / "pubring.gpg").is_file():
        return False
    dst = Path(mount_root) / "etc" / "pacman.d" / "gnupg"
    shutil.copytree(src, dst, dirs_exist_ok=True, ignore=shutil.ignore_patterns("S.*", "*.lock"))
    _emit(progress_cb, {"type": "log", "line": "Copied initialized pacman keyring from live host"})
    return True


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
            {
                "type": "log",
                "line": f"Offline install detected; skipping online hardware packages: {', '.join(skipped)}",
            },
        )
        return

    _ensure_mirrorlist(
        mirrorlist_path=Path(mount_root) / "etc" / "pacman.d" / "mirrorlist",
        progress_cb=progress_cb,
    )
    target_pubring = Path(mount_root) / "etc" / "pacman.d" / "gnupg" / "pubring.gpg"
    if not target_pubring.is_file():
        _run_logged(["arch-chroot", mount_root, "pacman-key", "--init"], progress_cb=progress_cb)
        _run_logged(["arch-chroot", mount_root, "pacman-key", "--populate", "archlinux"], progress_cb=progress_cb)

    hw_install_failed = False
    if missing_hw:
        install_pkgs = _prepare_hardware_install_packages(missing_hw)
        _emit(
            progress_cb,
            {"type": "log", "line": f"Installing hardware packages: {', '.join(install_pkgs)}"},
        )
        try:
            _run_pacman_with_retry(
                mount_root,
                install_pkgs,
                progress_cb=progress_cb,
                timeout=HARDWARE_PACMAN_TIMEOUT_SECONDS,
            )
        except RuntimeError as exc:
            hw_install_failed = True
            _emit(
                progress_cb,
                {
                    "type": "warn",
                    "message": f"Optional hardware package install failed ({', '.join(install_pkgs)}): {exc}",
                },
            )

    if (
        not hw_install_failed
        and ucode_missing_on_boot
        and hw.microcode_package
        and hw.microcode_image
        and not (Path(mount_root) / "boot" / hw.microcode_image).is_file()
    ):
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
                {
                    "type": "warn",
                    "message": f"Microcode package reinstall failed ({hw.microcode_package}): {exc}",
                },
            )
