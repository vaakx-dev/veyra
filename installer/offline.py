from __future__ import annotations

import shutil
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
LIVE_SQUASHFS_REL = Path("veyra") / "x86_64" / "airootfs.sfs"
DEFAULT_LINUX_PRESET = (
    'ALL_kver="/boot/vmlinuz-linux"\n'
    "PRESETS=('default' 'fallback')\n"
    'default_image="/boot/initramfs-linux.img"\n'
    'fallback_image="/boot/initramfs-linux-fallback.img"\n'
    'fallback_options="-S autodetect"\n'
)


def _find_live_squashfs(bootmnt_root: Path | None = None) -> Path | None:
    root = LIVE_BOOTMNT_ROOT if bootmnt_root is None else bootmnt_root
    preferred = root / LIVE_SQUASHFS_REL
    if preferred.is_file():
        return preferred
    if root.is_dir():
        for candidate in sorted(root.glob("*/x86_64/airootfs.sfs")):
            if candidate.is_file():
                return candidate
    return None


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
            fallback_kernel = sfs_path.parent.parent / "boot" / "x86_64" / "vmlinuz-linux"
            if fallback_kernel.is_file():
                kernel_src = fallback_kernel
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
    _run_logged(
        ["unsquashfs", "-f", "-no-progress", "-d", mount_root, "-excludes", str(sfs_path), "boot"],
        progress_cb=progress_cb,
    )
    _cleanup_live_iso_files(mount_root)
    _ensure_target_kernel_and_ucode(mount_root, sfs_path, progress_cb=progress_cb)
    _configure_target_pacman_conf(mount_root)
    _copy_host_pacman_keyring(mount_root, progress_cb=progress_cb)

    if hw.packages:
        missing_hw = _missing_pacman_packages(mount_root, list(hw.packages))
        if missing_hw:
            _ensure_mirrorlist(
                mirrorlist_path=Path(mount_root) / "etc" / "pacman.d" / "mirrorlist",
                progress_cb=progress_cb,
            )
            target_pubring = Path(mount_root) / "etc" / "pacman.d" / "gnupg" / "pubring.gpg"
            if not target_pubring.is_file():
                _run_logged(["arch-chroot", mount_root, "pacman-key", "--init"], progress_cb=progress_cb)
                _run_logged(["arch-chroot", mount_root, "pacman-key", "--populate", "archlinux"], progress_cb=progress_cb)
            _emit(
                progress_cb,
                {"type": "log", "line": f"Installing hardware packages: {', '.join(missing_hw)}"},
            )
            _run_pacman_with_retry(mount_root, missing_hw, progress_cb=progress_cb)
