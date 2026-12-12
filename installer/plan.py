from __future__ import annotations

import os
import shlex
import subprocess
from pathlib import Path
from typing import Any

from installer.bootloader import BootloaderConfig, build_bootloader_config
from installer.chroot import (
    render_greetd_config,
    render_greetd_pam_config,
    render_greetd_service_dropin,
    render_greeter_niri_config,
)
from installer.disk import DiskPlan, build_disk_plan, detect_live_boot_disks, parent_disk_path
from installer.hardware import HardwareProfile, detect_hardware
from installer.pacman import LOCAL_REPO_DB_NAME, LOCAL_REPO_DIR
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
    merged: list[str] = []
    seen: set[str] = set()
    for pkg in (*base_packages, *extra_packages):
        if pkg and pkg not in seen:
            seen.add(pkg)
            merged.append(pkg)
    return merged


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
            {"name": entry.name, "protocol": entry.protocol, "path": entry.path}
            for entry in bootloader.detected_os_entries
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
    live_disks = detect_live_boot_disks()
    candidates = {
        parent_disk_path(disk_plan.target_disk),
        parent_disk_path(disk_plan.root_partition),
    }
    if disk_plan.format_efi:
        candidates.add(parent_disk_path(disk_plan.efi_partition))
    conflict = candidates & live_disks
    if conflict:
        raise RuntimeError(f"Refusing to install onto live boot disk: {', '.join(sorted(conflict))}")


def build_install_plan(
    config: dict[str, Any],
    repo_root: Path,
    hardware: HardwareProfile | None = None,
    existing_esp_paths: list[str] | None = None,
    dry_run: bool = True,
    local_repo_dir: Path | None = None,
) -> dict[str, Any]:
    mount_root = str(config.get("mount_root") or "/mnt").rstrip("/") or "/mnt"
    mode = str(config.get("mode") or "dual-boot")
    target_disk = str(config.get("target_disk") or config.get("disk") or "")
    efi_partition = str(config.get("efi_partition") or "")
    root_partition = str(config.get("root_partition") or "")
    hostname = str(config.get("hostname") or "veyra")
    username = str(config.get("username") or "veyra")
    password = str(config.get("password") or "")
    timezone = str(config.get("timezone") or "UTC")
    locale = str(config.get("locale") or "en_US.UTF-8")
    keymap = str(config.get("keymap") or "us")
    requested_apps = [str(item) for item in (config.get("apps") or [])]
    enable_home_snapshots = bool(config.get("home_snapshots", True))

    hw = _resolve_hardware(config, hardware)
    base_packages = load_base_packages(repo_root)
    catalog = load_app_catalog(repo_root)
    selected_apps, skipped_apps = filter_opt_in_apps(requested_apps, catalog)

    resolved_local_repo = LOCAL_REPO_DIR if local_repo_dir is None else local_repo_dir
    has_local_repo = (resolved_local_repo / LOCAL_REPO_DB_NAME).is_file()
    pacman_opt_in = tuple(
        str(package)
        for app in selected_apps
        if app.get("method") == "pacman" and app.get("package")
        for package in (app["package"], *app.get("dependencies", []))
    )
    has_npm_apps = any(app.get("method") == "npm" and app.get("package") for app in selected_apps)
    npm_runtime = ("nodejs", "npm") if has_npm_apps else ()
    extra_pkgs = hw.packages + (("yay-bin",) if has_local_repo else ()) + pacman_opt_in + npm_runtime
    pacstrap_packages = _merge_packages(base_packages, extra_pkgs)

    disk_plan: DiskPlan = build_disk_plan(
        mode=mode,
        target_disk=target_disk,
        efi_partition=efi_partition,
        root_partition=root_partition,
        mount_root=mount_root,
        enable_home_snapshots=enable_home_snapshots,
    )

    esp_paths = existing_esp_paths
    if esp_paths is None and isinstance(config.get("esp_paths"), list):
        esp_paths = [str(item) for item in config["esp_paths"]]

    initial_uuid = str(config.get("root_uuid") or PLACEHOLDER_UUID)
    bootloader: BootloaderConfig = build_bootloader_config(
        root_uuid=initial_uuid,
        efi_partition=disk_plan.efi_partition,
        mount_root=mount_root,
        microcode_image=hw.microcode_image,
        kernel_params=hw.kernel_params,
        esp_root=None,
        existing_esp_paths=esp_paths if esp_paths is not None else [],
        is_uefi=hw.is_uefi,
        mode=disk_plan.mode,
        target_disk=disk_plan.target_disk,
    )

    pacstrap_cmd = ["pacstrap", "-K", mount_root, *pacstrap_packages]
    genfstab_cmd = ["genfstab", "-U", mount_root]

    greetd_config = render_greetd_config()
    greetd_pam_config = render_greetd_pam_config()
    greetd_service_dropin = render_greetd_service_dropin()
    greeter_niri_config = render_greeter_niri_config()
    hosts_content = (
        "127.0.0.1\tlocalhost\n"
        "::1\t\tlocalhost\n"
        f"127.0.1.1\t{hostname}.localdomain\t{hostname}\n"
    )
    environment_content = "".join(f"{key}={value}\n" for key, value in hw.env_vars.items())

    snapper_configs = "root home" if disk_plan.snapper_home_config else "root"

    files_to_write: dict[str, str] = {
        f"{mount_root}/etc/hostname": f"{hostname}\n",
        f"{mount_root}/etc/hosts": hosts_content,
        f"{mount_root}/etc/locale.conf": f"LANG={locale}\n",
        f"{mount_root}/etc/vconsole.conf": f"KEYMAP={keymap}\n",
        f"{mount_root}/etc/sudoers.d/10-wheel": "%wheel ALL=(ALL:ALL) ALL\n",
        f"{mount_root}/etc/greetd/config.toml": greetd_config,
        f"{mount_root}/etc/greetd/niri.kdl": greeter_niri_config,
        f"{mount_root}/etc/pam.d/greetd": greetd_pam_config,
        f"{mount_root}/etc/systemd/system/greetd.service.d/quiet.conf": greetd_service_dropin,
        f"{mount_root}/etc/snapper/configs/root": disk_plan.snapper_config,
        f"{mount_root}/etc/conf.d/snapper": f'SNAPPER_CONFIGS="{snapper_configs}"\n',
        f"{mount_root}/boot/limine/limine.conf": bootloader.limine_conf,
        f"{mount_root}/usr/local/bin/limine-snapper-sync": bootloader.snapper_sync_script,
        f"{mount_root}/etc/pacman.d/hooks/95-limine-snapper-sync.hook": bootloader.pacman_hook,
    }
    if disk_plan.snapper_home_config:
        files_to_write[f"{mount_root}/etc/snapper/configs/home"] = disk_plan.snapper_home_config
    if environment_content:
        files_to_write[f"{mount_root}/etc/environment"] = environment_content

    chroot_commands: list[list[str]] = [
        ["arch-chroot", mount_root, "systemd-machine-id-setup"],
        ["arch-chroot", mount_root, "ln", "-sf", f"/usr/share/zoneinfo/{timezone}", "/etc/localtime"],
        ["arch-chroot", mount_root, "hwclock", "--systohc"],
        ["arch-chroot", mount_root, "locale-gen"],
        ["arch-chroot", mount_root, "mkinitcpio", "-P"],
        ["arch-chroot", mount_root, "useradd", "-m", "-G", "wheel", "-s", "/usr/bin/fish", username],
        ["arch-chroot", mount_root, "chmod", "440", "/etc/sudoers.d/10-wheel"],
        ["arch-chroot", mount_root, "chmod", "755", "/usr/local/bin/limine-snapper-sync"],
        ["arch-chroot", mount_root, "chmod", "750", "/.snapshots"],
        ["arch-chroot", mount_root, "chown", "root:wheel", "/.snapshots"],
    ]
    if disk_plan.snapper_home_config:
        chroot_commands.extend(
            [
                ["arch-chroot", mount_root, "chmod", "750", "/home/.snapshots"],
                ["arch-chroot", mount_root, "chown", "root:wheel", "/home/.snapshots"],
            ]
        )

    chroot_commands.extend(
        [
            ["arch-chroot", mount_root, "systemctl", "enable", *ENABLED_SERVICES],
            ["mkdir", "-p", f"{mount_root}/opt/veyra", f"{mount_root}/usr/local/bin"],
            ["cp", "-a", f"{repo_root}/.", f"{mount_root}/opt/veyra/"],
            ["ln", "-sfn", "/opt/veyra/cli/veyra", f"{mount_root}/usr/local/bin/veyra"],
            ["arch-chroot", mount_root, "su", "-", username, "-c", "veyra apply"],
            ["arch-chroot", mount_root, "su", "-", username, "-c", "touch ~/.config/veyra/welcome-pending"],
        ]
    )

    plan: dict[str, Any] = {
        "mount_root": mount_root,
        "hostname": hostname,
        "username": username,
        "timezone": timezone,
        "locale": locale,
        "keymap": keymap,
        "hardware": hw.to_dict(),
        "disk": disk_plan.to_dict(),
        "disk_plan_obj": disk_plan,
        "base_packages": base_packages,
        "pacstrap_packages": pacstrap_packages,
        "pacstrap_command": pacstrap_cmd,
        "genfstab_command": genfstab_cmd,
        "bootloader": {},
        "files_to_write": files_to_write,
        "chroot_commands": chroot_commands,
        "enabled_services": list(ENABLED_SERVICES),
        "selected_apps": selected_apps,
        "skipped_apps": skipped_apps,
        "_password": password,
        "_root_uuid_override": config.get("root_uuid"),
        "_esp_paths_override": esp_paths,
        "_hardware_obj": hw,
        "_local_repo_dir": str(resolved_local_repo),
        "_has_local_repo": has_local_repo,
        "_bootloader_deferred": not dry_run,
    }
    _apply_bootloader_to_plan(plan, bootloader)
    return plan


def _serializable_plan(plan: dict[str, Any]) -> dict[str, Any]:
    return {
        key: value
        for key, value in plan.items()
        if key != "disk_plan_obj" and not key.startswith("_")
    }


def format_install_plan(plan: dict[str, Any]) -> str:
    hw = plan["hardware"]
    disk = plan["disk"]
    lines: list[str] = [
        "=== Veyra Install Plan ===",
        f"Mode       : {disk['mode']} (format_efi={disk['format_efi']})",
        f"EFI Part   : {disk['efi_partition']}",
        f"Root Part  : {disk['root_partition']}",
        f"Hostname   : {plan['hostname']}",
        f"Username   : {plan['username']} (shell=/usr/bin/fish)",
        f"Timezone   : {plan['timezone']}",
        f"Locale     : {plan['locale']}",
        f"Keymap     : {plan['keymap']}",
        "",
        "--- Hardware ---",
        f"Firmware   : {'UEFI' if hw.get('is_uefi', True) else 'BIOS'}",
        f"CPU        : {hw['cpu_vendor']} ({hw['microcode_package'] or 'none'})",
        f"GPU        : {', '.join(hw['gpu_vendors']) if hw['gpu_vendors'] else 'none'}",
        f"Laptop     : {hw['is_laptop']}",
        f"HW Packages: {', '.join(hw['packages']) if hw['packages'] else 'none'}",
        "",
        "--- Disk & Btrfs Subvolumes ---",
    ]
    for cmd in disk["commands"]:
        lines.append(f"  {shlex.join(cmd)}")

    lines.extend(
        [
            "",
            f"--- Pacstrap ({len(plan['pacstrap_packages'])} packages) ---",
            f"  {shlex.join(plan['pacstrap_command'])}",
            f"  {shlex.join(plan['genfstab_command'])}",
            "",
            "--- Bootloader (Limine) ---",
        ]
    )
    for cmd in plan["bootloader"]["install_commands"]:
        lines.append(f"  {shlex.join(cmd)}")
    lines.append("")
    lines.append(plan["bootloader"]["limine_conf"].rstrip("\n"))

    lines.extend(["", "--- Generated Config Files ---"])
    for path in sorted(plan["files_to_write"]):
        lines.append(f"  write {path}")

    lines.extend(["", "--- Chroot & System Setup ---"])
    for cmd in plan["chroot_commands"]:
        lines.append(f"  {shlex.join(cmd)}")

    lines.extend(["", "--- Opt-in Apps ---"])
    selected_ids = [app["id"] for app in plan["selected_apps"]]
    lines.append(f"  Selected : {', '.join(selected_ids) if selected_ids else 'none'}")
    if plan["skipped_apps"]:
        skipped_text = ", ".join(f"{item['id']} ({item['reason']})" for item in plan["skipped_apps"])
        lines.append(f"  Skipped  : {skipped_text}")

    return "\n".join(lines) + "\n"
