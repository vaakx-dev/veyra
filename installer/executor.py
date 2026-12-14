from __future__ import annotations

import subprocess
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Callable, Iterator

from installer.bootloader import build_bootloader_config
from installer.chroot import (
    _cleanup_mount,
    _install_opt_in_apps_in_chroot,
    add_mkinitcpio_modules,
    configure_mkinitcpio_fast_compression,
    enable_locale_in_gen,
    persist_live_nm_connections,
    set_chroot_passwords,
    strip_fstab_subvolid,
)
from installer.disk import DiskPlan, execute_disk_plan
from installer.hardware import NVIDIA_KMS_MODULES, HardwareProfile
from installer.offline import _find_live_squashfs, _install_base_system_offline
from installer.pacman import (
    LOCAL_REPO_DIR,
    _configure_target_pacman_conf,
    _ensure_mirrorlist,
    _ensure_pacman_keyring,
    run_pacstrap,
)
from installer.plan import (
    _apply_bootloader_to_plan,
    _detect_root_uuid,
    _run_preflight_checks,
)
from installer.runner import INSTALL_STEPS, ProgressCallback, _emit, _emit_step, _run_logged


@contextmanager
def _step(progress_cb: ProgressCallback | None, index: int) -> Iterator[None]:
    _emit_step(progress_cb, index, "running")
    yield
    _emit_step(progress_cb, index, "done")


def _execute_dry_run(progress_cb: ProgressCallback | None) -> None:
    for idx, label in enumerate(INSTALL_STEPS, start=1):
        with _step(progress_cb, idx):
            _emit(progress_cb, {"type": "log", "line": f"[dry-run] {label}"})
    _emit(progress_cb, {"type": "done", "message": "Installation complete"})


def _step_install_base(
    plan: dict[str, Any],
    mount_root: str,
    hw: HardwareProfile,
    progress_cb: ProgressCallback | None,
    *,
    find_live_squashfs: Callable[[], Path | None],
    ensure_mirrorlist: Callable[..., bool],
    ensure_pacman_keyring: Callable[..., bool],
) -> None:
    live_sfs = find_live_squashfs()
    if live_sfs is not None:
        _install_base_system_offline(mount_root=mount_root, sfs_path=live_sfs, hw=hw, progress_cb=progress_cb)
        return

    _emit(progress_cb, {"type": "log", "line": "No live squashfs image found; falling back to online pacstrap"})
    ensure_mirrorlist(progress_cb=progress_cb)
    ensure_pacman_keyring(progress_cb=progress_cb)
    local_repo_dir = Path(plan.get("_local_repo_dir") or str(LOCAL_REPO_DIR))
    run_pacstrap(
        mount_root=mount_root,
        packages=plan["pacstrap_packages"],
        local_repo_dir=local_repo_dir,
        progress_cb=progress_cb,
    )


def _step_generate_fstab(plan: dict[str, Any], mount_root: str) -> None:
    fstab_proc = subprocess.run(plan["genfstab_command"], capture_output=True, text=True, check=True)
    fstab_path = Path(mount_root) / "etc" / "fstab"
    fstab_path.parent.mkdir(parents=True, exist_ok=True)
    with fstab_path.open("a", encoding="utf-8") as handle:
        handle.write(strip_fstab_subvolid(fstab_proc.stdout))


def _step_write_config(
    plan: dict[str, Any],
    disk_plan: DiskPlan,
    mount_root: str,
    hw: HardwareProfile,
    real_uuid: str,
    progress_cb: ProgressCallback | None,
    *,
    persist_nm_connections: Callable[..., list[str]],
) -> None:
    esp_paths_override = plan.get("_esp_paths_override")
    boot_root = Path(f"{mount_root}/boot")
    if hw.microcode_image and not (boot_root / hw.microcode_image).is_file():
        _emit(
            progress_cb,
            {"type": "log", "line": f"Microcode image {hw.microcode_image} not found in {boot_root}; omitting from limine.conf"},
        )
    bootloader = build_bootloader_config(
        root_uuid=real_uuid,
        efi_partition=disk_plan.efi_partition,
        mount_root=mount_root,
        microcode_image=hw.microcode_image,
        kernel_params=hw.kernel_params,
        esp_root=boot_root if esp_paths_override is None else None,
        existing_esp_paths=esp_paths_override,
        is_uefi=hw.is_uefi,
        mode=disk_plan.mode,
        target_disk=disk_plan.target_disk,
        boot_root=boot_root,
    )
    _apply_bootloader_to_plan(plan, bootloader)

    for file_path, content in plan["files_to_write"].items():
        target = Path(file_path)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")

    locale_gen_path = Path(mount_root) / "etc" / "locale.gen"
    locale_gen_text = locale_gen_path.read_text(encoding="utf-8") if locale_gen_path.is_file() else ""
    locale_gen_path.parent.mkdir(parents=True, exist_ok=True)
    locale_gen_path.write_text(enable_locale_in_gen(locale_gen_text, plan["locale"]), encoding="utf-8")

    _configure_target_pacman_conf(mount_root)

    mkinitcpio_path = Path(mount_root) / "etc" / "mkinitcpio.conf"
    if mkinitcpio_path.is_file():
        mk_text = configure_mkinitcpio_fast_compression(mkinitcpio_path.read_text(encoding="utf-8"))
        if "nvidia" in hw.gpu_vendors:
            mk_text = add_mkinitcpio_modules(mk_text, NVIDIA_KMS_MODULES)
        mkinitcpio_path.write_text(mk_text, encoding="utf-8")

    persist_nm_connections(mount_root, progress_cb=progress_cb)


def _step_configure_system(plan: dict[str, Any], mount_root: str, progress_cb: ProgressCallback | None) -> None:
    password = str(plan.get("_password") or "")
    for cmd in plan["chroot_commands"]:
        if len(cmd) >= 4 and cmd[2] == "hwclock":
            subprocess.run(cmd, stdin=subprocess.DEVNULL, check=False)
            continue
        _run_logged(cmd, progress_cb=progress_cb)
        if len(cmd) >= 3 and cmd[2] == "useradd" and password:
            set_chroot_passwords(mount_root, plan["username"], password)


def execute_install_plan(
    plan: dict[str, Any],
    dry_run: bool = False,
    progress_cb: ProgressCallback | None = None,
    *,
    run_preflight: Callable[[dict[str, Any]], None] = _run_preflight_checks,
    find_live_squashfs: Callable[[], Path | None] = _find_live_squashfs,
    ensure_mirrorlist: Callable[..., bool] = _ensure_mirrorlist,
    ensure_pacman_keyring: Callable[..., bool] = _ensure_pacman_keyring,
    persist_nm_connections: Callable[..., list[str]] = persist_live_nm_connections,
) -> None:
    if dry_run:
        _execute_dry_run(progress_cb)
        return

    run_preflight(plan)
    disk_plan: DiskPlan = plan["disk_plan_obj"]
    mount_root = plan["mount_root"]
    hw: HardwareProfile = plan["_hardware_obj"]
    mounted = False

    try:
        with _step(progress_cb, 1):
            execute_disk_plan(disk_plan, dry_run=False)
            mounted = True
            real_uuid = _detect_root_uuid(disk_plan.root_partition, dry_run=False, override=plan.get("_root_uuid_override"))
            _emit(progress_cb, {"type": "log", "line": f"Detected root Btrfs UUID: {real_uuid}"})

        with _step(progress_cb, 2):
            _step_install_base(
                plan, mount_root, hw, progress_cb,
                find_live_squashfs=find_live_squashfs,
                ensure_mirrorlist=ensure_mirrorlist,
                ensure_pacman_keyring=ensure_pacman_keyring,
            )

        with _step(progress_cb, 3):
            _step_generate_fstab(plan, mount_root)

        with _step(progress_cb, 4):
            _step_write_config(
                plan, disk_plan, mount_root, hw, real_uuid, progress_cb,
                persist_nm_connections=persist_nm_connections,
            )

        with _step(progress_cb, 5):
            for cmd in plan["bootloader"]["install_commands"]:
                _run_logged(cmd, progress_cb=progress_cb)

        with _step(progress_cb, 6):
            _step_configure_system(plan, mount_root, progress_cb)

        with _step(progress_cb, 7):
            _install_opt_in_apps_in_chroot(
                mount_root=mount_root,
                username=plan["username"],
                selected_apps=plan["selected_apps"],
                progress_cb=progress_cb,
            )

        with _step(progress_cb, 8):
            pass
        _emit(progress_cb, {"type": "done", "message": "Installation complete"})
    finally:
        if mounted:
            _cleanup_mount(mount_root)
