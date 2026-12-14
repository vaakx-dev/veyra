from __future__ import annotations

import os
import re
import shutil
import subprocess
import threading
from pathlib import Path
from typing import Callable

from installer.runner import ProgressCallback, _emit, _run_logged

LIVE_BOOTMNT_ROOT = Path("/run/archiso/bootmnt")
LIVE_COPYTORAM_SFS = Path("/run/archiso/copytoram/airootfs.sfs")
LIVE_SQUASHFS_REL = Path("veyra") / "x86_64" / "airootfs.sfs"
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
LIVE_ISO_CLEANUP_PATHS: tuple[str, ...] = (
    "etc/systemd/system/getty@tty1.service.d/autologin.conf",
    "etc/systemd/system/systemd-firstboot.service",
    "etc/systemd/system/pacman-init.service",
    "etc/systemd/system/multi-user.target.wants/pacman-init.service",
    "etc/mkinitcpio.conf.d/archiso.conf",
    "root/.bash_profile",
    "etc/machine-id",
    "etc/hostname",
)


def _find_live_squashfs(
    bootmnt_root: Path | None = None,
    copytoram_sfs: Path | None = None,
    default_bootmnt_root: Path = LIVE_BOOTMNT_ROOT,
) -> Path | None:
    if copytoram_sfs is not None:
        if copytoram_sfs.is_file():
            return copytoram_sfs
    elif bootmnt_root is None and LIVE_COPYTORAM_SFS.is_file():
        return LIVE_COPYTORAM_SFS
    root = default_bootmnt_root if bootmnt_root is None else bootmnt_root
    preferred = root / LIVE_SQUASHFS_REL
    if preferred.is_file():
        return preferred
    if root.is_dir():
        for candidate in sorted(root.glob("*/x86_64/airootfs.sfs")):
            if candidate.is_file():
                return candidate
    return None


def _get_mount_used_bytes(mount_root: str) -> int | None:
    statvfs = getattr(os, "statvfs", None)
    if statvfs is None:
        return None
    try:
        st = statvfs(mount_root)
        return max(0, (st.f_blocks - st.f_bfree) * st.f_frsize)
    except OSError:
        return None


def _estimate_unpacked_bytes(sfs_path: Path, superblock_text: str | None = None) -> int:
    text = superblock_text
    if text is None:
        try:
            probe = subprocess.run(
                ["unsquashfs", "-s", str(sfs_path)],
                stdin=subprocess.DEVNULL, capture_output=True, text=True, check=False, timeout=5,
            )
            text = probe.stdout if probe.returncode == 0 else None
        except (OSError, subprocess.SubprocessError):
            text = None
    ratio = 3.0
    compressed_bytes = 0
    if text:
        comp = re.search(r"Compression\s+(\w+)", text, re.IGNORECASE)
        if comp and comp.group(1).lower() == "xz":
            ratio = 3.6
        size = re.search(r"Filesystem size\s+([0-9]+(?:\.[0-9]+)?)\s*Kbytes", text, re.IGNORECASE)
        if size:
            compressed_bytes = int(float(size.group(1)) * 1024)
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
    overall_pct = max(start_percent, min(end_percent, start_percent + int(fraction * (end_percent - start_percent))))
    return unpack_pct, overall_pct


def _run_unsquashfs_with_progress(
    mount_root: str,
    sfs_path: Path,
    progress_cb: ProgressCallback | None = None,
    poll_interval: float = UNPACK_POLL_INTERVAL_SECONDS,
    *,
    get_used_bytes: Callable[[str], int | None] = _get_mount_used_bytes,
    estimate_bytes: Callable[[Path], int] = _estimate_unpacked_bytes,
    run_logged: Callable[..., None] = _run_logged,
) -> None:
    initial_used = get_used_bytes(mount_root)
    expected_bytes = estimate_bytes(sfs_path)
    stop_event = threading.Event()
    monitor_thread: threading.Thread | None = None

    if initial_used is not None:
        def _monitor() -> None:
            last_unpack, last_overall = -1, -1
            while not stop_event.wait(poll_interval):
                current_used = get_used_bytes(mount_root)
                if current_used is None:
                    continue
                unpack_pct, overall_pct = _compute_unpack_progress(max(0, current_used - initial_used), expected_bytes)
                if unpack_pct > last_unpack or overall_pct > last_overall:
                    last_unpack, last_overall = max(last_unpack, unpack_pct), max(last_overall, overall_pct)
                    _emit(progress_cb, {"type": "progress", "percent": last_overall})
                    _emit(progress_cb, {"type": "log", "line": f"Unpacking system image... {last_unpack}%"})

        monitor_thread = threading.Thread(target=_monitor, daemon=True)
        monitor_thread.start()

    try:
        run_logged(
            ["unsquashfs", "-f", "-no-progress", "-d", mount_root, "-excludes", str(sfs_path), "boot"],
            progress_cb=progress_cb,
        )
    finally:
        stop_event.set()
        if monitor_thread is not None:
            monitor_thread.join(timeout=2)

    _emit(progress_cb, {"type": "progress", "percent": UNPACK_PROGRESS_END})
    _emit(progress_cb, {"type": "log", "line": "Unpacking system image... 100%"})


def _cleanup_live_iso_files(mount_root: str) -> None:
    root = Path(mount_root)
    for rel in LIVE_ISO_CLEANUP_PATHS:
        target = root / rel
        if target.is_symlink() or target.exists():
            target.unlink(missing_ok=True)
    autologin_dir = root / "etc" / "systemd" / "system" / "getty@tty1.service.d"
    if autologin_dir.is_dir():
        try:
            autologin_dir.rmdir()
        except OSError:
            pass


def _find_kernel_source(root: Path, sfs_path: Path, bootmnt_root: Path) -> Path | None:
    modules_dir = root / "usr" / "lib" / "modules"
    if modules_dir.is_dir():
        for candidate in sorted(modules_dir.glob("*/vmlinuz")):
            if candidate.is_file():
                return candidate
    for fallback in (
        sfs_path.parent.parent / "boot" / "x86_64" / "vmlinuz-linux",
        bootmnt_root / "veyra" / "boot" / "x86_64" / "vmlinuz-linux",
    ):
        if fallback.is_file():
            return fallback
    return None


def _ensure_target_kernel_and_ucode(
    mount_root: str,
    sfs_path: Path,
    progress_cb: ProgressCallback | None = None,
    *,
    bootmnt_root: Path = LIVE_BOOTMNT_ROOT,
) -> None:
    root = Path(mount_root)
    boot_dir = root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    target_vmlinuz = boot_dir / "vmlinuz-linux"
    if not target_vmlinuz.is_file():
        kernel_src = _find_kernel_source(root, sfs_path, bootmnt_root)
        if kernel_src is not None:
            shutil.copy2(kernel_src, target_vmlinuz)
            _emit(progress_cb, {"type": "log", "line": f"Installed kernel image from {kernel_src}"})

    iso_boot_dirs = (sfs_path.parent.parent / "boot", bootmnt_root / "veyra" / "boot")
    for ucode_name in ("intel-ucode.img", "amd-ucode.img"):
        dst = boot_dir / ucode_name
        if dst.is_file():
            continue
        src = next((d / ucode_name for d in iso_boot_dirs if (d / ucode_name).is_file()), None)
        if src is not None:
            shutil.copy2(src, dst)
            _emit(progress_cb, {"type": "log", "line": f"Installed microcode image: {ucode_name}"})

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
