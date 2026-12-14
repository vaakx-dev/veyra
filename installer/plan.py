from __future__ import annotations

import os
import subprocess
from pathlib import Path
from typing import Any

from installer.bootloader import BootloaderConfig, build_bootloader_config
from installer.chroot_config import (
    render_greetd_config,
    render_greetd_pam_config,
    render_greetd_service_dropin,
    render_greeter_niri_config,
)
from installer.disk import DiskPlan, build_disk_plan
from installer.disk_probe import detect_live_boot_disks, parent_disk_path
from installer.hardware import HardwareProfile, detect_hardware
from installer.pacman import LOCAL_REPO_DB_NAME, LOCAL_REPO_DIR, selected_packages
from installer.plan_format import _serializable_plan, format_install_plan
from installer.probe import filter_opt_in_apps, load_app_catalog, load_base_packages

PLACEHOLDER_UUID = "00000000-0000-4000-8000-000000000000"
ENABLED_SERVICES: tuple[str, ...] = (
    "NetworkManager",
    "bluetooth",
    "power-profiles-daemon",
    "greetd",
    "snapper-timeline.timer",
    "snapper-cleanup.timer",
)


def _merge_packages(base_packages: list[str], extra_packages: tuple[str, ...]) -> list[str]:
    return list(dict.fromkeys(pkg for pkg in (*base_packages, *extra_packages) if pkg))


def _resolve_hardware(config: dict[str, Any], hardware: HardwareProfile | None) -> HardwareProfile:
    if hardware is not None:
        return hardware
    probe = config.get("hardware_probe")
    if isinstance(probe, dict):
        return detect_hardware(
            cpuinfo_text=probe.get("cpuinfo"),
            lspci_text=probe.get("lspci"),
            power_supply_entries=probe.get("power_supply"),
            backlight_entries=probe.get("backlight"),
            is_uefi=probe.get("is_uefi"),
        )
    return detect_hardware()


def _detect_root_uuid(root_partition: str, dry_run: bool, override: str | None = None) -> str:
    if override:
        return override
    if dry_run:
        return PLACEHOLDER_UUID
    proc = subprocess.run(
        ["blkid", "-s", "UUID", "-o", "value", root_partition],
        capture_output=True,
        text=True,
        check=True,
    )
    uuid = proc.stdout.strip()
    if not uuid:
        raise RuntimeError(f"Could not determine UUID for {root_partition}")
    return uuid


def _apply_bootloader_to_plan(plan: dict[str, Any], bootloader: BootloaderConfig) -> None:
    mount_root = plan["mount_root"]
    plan["bootloader"] = {
        "limine_conf": bootloader.limine_conf,
        "snapper_sync_script": bootloader.snapper_sync_script,
        "pacman_hook": bootloader.pacman_hook,
        "install_commands": [list(cmd) for cmd in bootloader.install_commands],
        "detected_os_entries": [
            {"name": e.name, "protocol": e.protocol, "path": e.path}
            for e in bootloader.detected_os_entries
        ],
        "is_uefi": bootloader.is_uefi,
    }
    plan["files_to_write"][f"{mount_root}/boot/limine/limine.conf"] = bootloader.limine_conf
    plan["files_to_write"][f"{mount_root}/usr/local/bin/limine-snapper-sync"] = bootloader.snapper_sync_script
    plan["files_to_write"][f"{mount_root}/etc/pacman.d/hooks/95-limine-snapper-sync.hook"] = bootloader.pacman_hook


def _run_preflight_checks(plan: dict[str, Any]) -> None:
    if hasattr(os, "geteuid") and os.geteuid() != 0:
        raise PermissionError("veyra-install must be run as root")
    disk_plan: DiskPlan = plan["disk_plan_obj"]
    candidates = {
        parent_disk_path(disk_plan.target_disk),
        parent_disk_path(disk_plan.root_partition),
    }
    if disk_plan.format_efi:
        candidates.add(parent_disk_path(disk_plan.efi_partition))
    conflict = candidates & detect_live_boot_disks()
    if conflict:
        raise RuntimeError(f"Refusing to install onto live boot disk: {', '.join(sorted(conflict))}")


def _normalize_install_config(config: dict[str, Any]) -> dict[str, Any]:
    return {
        "mount_root": str(config.get("mount_root") or "/mnt").rstrip("/") or "/mnt",
        "mode": str(config.get("mode") or "dual-boot"),
        "target_disk": str(config.get("target_disk") or config.get("disk") or ""),
        "efi_partition": str(config.get("efi_partition") or ""),
        "root_partition": str(config.get("root_partition") or ""),
        "hostname": str(config.get("hostname") or "veyra"),
        "username": str(config.get("username") or "veyra"),
        "password": str(config.get("password") or ""),
        "timezone": str(config.get("timezone") or "UTC"),
        "locale": str(config.get("locale") or "en_US.UTF-8"),
        "keymap": str(config.get("keymap") or "us"),
        "apps": [str(item) for item in (config.get("apps") or [])],
        "home_snapshots": bool(config.get("home_snapshots", True)),
    }


def _build_target_files(
    cfg: dict[str, Any],
    hw: HardwareProfile,
    disk_plan: DiskPlan,
    bootloader: BootloaderConfig,
) -> dict[str, str]:
    mount_root, hostname = cfg["mount_root"], cfg["hostname"]
    hosts = f"127.0.0.1\tlocalhost\n::1\t\tlocalhost\n127.0.1.1\t{hostname}.localdomain\t{hostname}\n"
    snapper_configs = "root home" if disk_plan.snapper_home_config else "root"
    files: dict[str, str] = {
        f"{mount_root}/etc/hostname": f"{hostname}\n",
        f"{mount_root}/etc/hosts": hosts,
        f"{mount_root}/etc/locale.conf": f"LANG={cfg['locale']}\n",
        f"{mount_root}/etc/vconsole.conf": f"KEYMAP={cfg['keymap']}\n",
        f"{mount_root}/etc/sudoers.d/10-wheel": "%wheel ALL=(ALL:ALL) ALL\n",
        f"{mount_root}/etc/greetd/config.toml": render_greetd_config(),
        f"{mount_root}/etc/greetd/niri.kdl": render_greeter_niri_config(),
        f"{mount_root}/etc/pam.d/greetd": render_greetd_pam_config(),
        f"{mount_root}/etc/systemd/system/greetd.service.d/quiet.conf": render_greetd_service_dropin(),
        f"{mount_root}/etc/snapper/configs/root": disk_plan.snapper_config,
        f"{mount_root}/etc/conf.d/snapper": f'SNAPPER_CONFIGS="{snapper_configs}"\n',
        f"{mount_root}/boot/limine/limine.conf": bootloader.limine_conf,
        f"{mount_root}/usr/local/bin/limine-snapper-sync": bootloader.snapper_sync_script,
        f"{mount_root}/etc/pacman.d/hooks/95-limine-snapper-sync.hook": bootloader.pacman_hook,
    }
    if disk_plan.snapper_home_config:
        files[f"{mount_root}/etc/snapper/configs/home"] = disk_plan.snapper_home_config
    env_content = "".join(f"{k}={v}\n" for k, v in hw.env_vars.items())
    if env_content:
        files[f"{mount_root}/etc/environment"] = env_content
    return files


def _build_chroot_commands(cfg: dict[str, Any], repo_root: Path, disk_plan: DiskPlan) -> list[list[str]]:
    m, user = cfg["mount_root"], cfg["username"]
    cmds: list[list[str]] = [
        ["arch-chroot", m, "systemd-machine-id-setup"],
        ["arch-chroot", m, "ln", "-sf", f"/usr/share/zoneinfo/{cfg['timezone']}", "/etc/localtime"],
        ["arch-chroot", m, "hwclock", "--systohc"],
        ["arch-chroot", m, "locale-gen"],
        ["arch-chroot", m, "mkinitcpio", "-P"],
        ["arch-chroot", m, "useradd", "-m", "-G", "wheel", "-s", "/usr/bin/fish", user],
        ["arch-chroot", m, "chmod", "440", "/etc/sudoers.d/10-wheel"],
        ["arch-chroot", m, "chmod", "755", "/usr/local/bin/limine-snapper-sync"],
        ["arch-chroot", m, "chmod", "750", "/.snapshots"],
        ["arch-chroot", m, "chown", "root:wheel", "/.snapshots"],
    ]
    if disk_plan.snapper_home_config:
        cmds.extend([
            ["arch-chroot", m, "chmod", "750", "/home/.snapshots"],
            ["arch-chroot", m, "chown", "root:wheel", "/home/.snapshots"],
        ])
    cmds.extend([
        ["arch-chroot", m, "systemctl", "enable", *ENABLED_SERVICES],
        ["mkdir", "-p", f"{m}/opt/veyra", f"{m}/usr/local/bin"],
        ["cp", "-a", f"{repo_root}/.", f"{m}/opt/veyra/"],
        ["ln", "-sfn", "/opt/veyra/cli/veyra", f"{m}/usr/local/bin/veyra"],
        ["arch-chroot", m, "su", "-", user, "-c", "veyra apply"],
        ["arch-chroot", m, "su", "-", user, "-c", "touch ~/.config/veyra/welcome-pending"],
    ])
    return cmds


def build_install_plan(
    config: dict[str, Any],
    repo_root: Path,
    hardware: HardwareProfile | None = None,
    existing_esp_paths: list[str] | None = None,
    dry_run: bool = True,
    local_repo_dir: Path | None = None,
) -> dict[str, Any]:
    cfg = _normalize_install_config(config)
    hw = _resolve_hardware(config, hardware)
    base_packages = load_base_packages(repo_root)
    selected_apps, skipped_apps = filter_opt_in_apps(cfg["apps"], load_app_catalog(repo_root))

    resolved_local_repo = LOCAL_REPO_DIR if local_repo_dir is None else local_repo_dir
    has_local_repo = (resolved_local_repo / LOCAL_REPO_DB_NAME).is_file()
    local_packages = ("yay-bin",) if has_local_repo else ()
    pacstrap_packages = _merge_packages(base_packages, (*hw.packages, *local_packages, *selected_packages(selected_apps)))

    disk_plan = build_disk_plan(
        mode=cfg["mode"],
        target_disk=cfg["target_disk"],
        efi_partition=cfg["efi_partition"],
        root_partition=cfg["root_partition"],
        mount_root=cfg["mount_root"],
        enable_home_snapshots=cfg["home_snapshots"],
    )
    esp_paths = existing_esp_paths
    if esp_paths is None and isinstance(config.get("esp_paths"), list):
        esp_paths = [str(item) for item in config["esp_paths"]]

    bootloader = build_bootloader_config(
        root_uuid=str(config.get("root_uuid") or PLACEHOLDER_UUID),
        efi_partition=disk_plan.efi_partition,
        mount_root=cfg["mount_root"],
        microcode_image=hw.microcode_image,
        kernel_params=hw.kernel_params,
        esp_root=None,
        existing_esp_paths=esp_paths if esp_paths is not None else [],
        is_uefi=hw.is_uefi,
        mode=disk_plan.mode,
        target_disk=disk_plan.target_disk,
    )

    mount_root = cfg["mount_root"]
    plan: dict[str, Any] = {
        "mount_root": mount_root,
        "hostname": cfg["hostname"],
        "username": cfg["username"],
        "timezone": cfg["timezone"],
        "locale": cfg["locale"],
        "keymap": cfg["keymap"],
        "hardware": hw.to_dict(),
        "disk": disk_plan.to_dict(),
        "disk_plan_obj": disk_plan,
        "base_packages": base_packages,
        "pacstrap_packages": pacstrap_packages,
        "pacstrap_command": ["pacstrap", "-K", mount_root, *pacstrap_packages],
        "genfstab_command": ["genfstab", "-U", mount_root],
        "bootloader": {},
        "files_to_write": _build_target_files(cfg, hw, disk_plan, bootloader),
        "chroot_commands": _build_chroot_commands(cfg, repo_root, disk_plan),
        "enabled_services": list(ENABLED_SERVICES),
        "selected_apps": selected_apps,
        "skipped_apps": skipped_apps,
        "_password": cfg["password"],
        "_root_uuid_override": config.get("root_uuid"),
        "_esp_paths_override": esp_paths,
        "_hardware_obj": hw,
        "_local_repo_dir": str(resolved_local_repo),
        "_has_local_repo": has_local_repo,
        "_bootloader_deferred": not dry_run,
    }
    _apply_bootloader_to_plan(plan, bootloader)
    return plan
