#!/usr/bin/env python3
from __future__ import annotations

import argparse
import collections
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Callable

REPO_ROOT_DEFAULT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT_DEFAULT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT_DEFAULT))

from installer.bootloader import BootloaderConfig, build_bootloader_config
from installer.disk import (
    DiskPlan,
    build_disk_plan,
    detect_live_boot_disks,
    execute_disk_plan,
    list_candidate_disks,
    parent_disk_path,
)
from installer.hardware import NVIDIA_KMS_MODULES, HardwareProfile, detect_hardware
from installer.network import connect_wifi, probe_network, scan_wifi
from installer.tui import DEFAULT_KEYMAPS, is_app_available, run_tui_wizard

ProgressCallback = Callable[[dict[str, Any]], None]

PLACEHOLDER_UUID = "00000000-0000-4000-8000-000000000000"
LOCAL_REPO_DIR = Path("/opt/veyra/repo")
LOCAL_REPO_DB_NAME = "veyra-local.db.tar.gz"
LIVE_BOOTMNT_ROOT = Path("/run/archiso/bootmnt")
LIVE_SQUASHFS_REL = Path("veyra") / "x86_64" / "airootfs.sfs"
DEFAULT_LINUX_PRESET = (
    'ALL_kver="/boot/vmlinuz-linux"\n'
    "PRESETS=('default' 'fallback')\n"
    'default_image="/boot/initramfs-linux.img"\n'
    'fallback_image="/boot/initramfs-linux-fallback.img"\n'
    'fallback_options="-S autodetect"\n'
)
DEFAULT_PARALLEL_DOWNLOADS = 10
OPT_IN_APP_TIMEOUT_SECONDS = 600
DEFAULT_MIRRORS: tuple[str, ...] = (
    "Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch",
    "Server = https://fastly.mirror.pkgbuild.com/$repo/os/$arch",
    "Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch",
)

ENABLED_SERVICES: tuple[str, ...] = (
    "NetworkManager",
    "bluetooth",
    "power-profiles-daemon",
    "greetd",
    "snapper-timeline.timer",
    "snapper-cleanup.timer",
)

FALLBACK_TIMEZONES: tuple[str, ...] = (
    "UTC",
    "America/New_York",
    "America/Chicago",
    "America/Denver",
    "America/Los_Angeles",
    "America/Toronto",
    "America/Sao_Paulo",
    "Europe/London",
    "Europe/Berlin",
    "Europe/Paris",
    "Europe/Madrid",
    "Europe/Rome",
    "Europe/Amsterdam",
    "Europe/Stockholm",
    "Europe/Warsaw",
    "Asia/Dubai",
    "Asia/Kolkata",
    "Asia/Singapore",
    "Asia/Shanghai",
    "Asia/Seoul",
    "Asia/Tokyo",
    "Australia/Sydney",
    "Australia/Melbourne",
    "Pacific/Auckland",
)

INSTALL_STEPS: tuple[str, ...] = (
    "Partitioning & formatting disk",
    "Installing base system",
    "Generating filesystem table (fstab)",
    "Writing system configuration",
    "Installing Limine bootloader",
    "Configuring system & user",
    "Installing opt-in applications",
    "Finalizing installation",
)


def load_base_packages(repo_root: Path) -> list[str]:
    packages_path = repo_root / "base" / "packages.txt"
    packages: list[str] = []
    for line in packages_path.read_text(encoding="utf-8").splitlines():
        token = line.strip()
        if token and token not in packages:
            packages.append(token)
    return packages


def load_app_catalog(repo_root: Path) -> list[dict[str, Any]]:
    catalog_path = repo_root / "apps" / "catalog.json"
    data = json.loads(catalog_path.read_text(encoding="utf-8"))
    apps = data.get("apps", [])
    return apps if isinstance(apps, list) else []


def list_timezones(zoneinfo_dir: Path | None = None) -> list[str]:
    base = Path("/usr/share/zoneinfo") if zoneinfo_dir is None else zoneinfo_dir
    tab_file = base / "zone1970.tab"
    if tab_file.is_file():
        zones: list[str] = ["UTC"]
        seen: set[str] = {"UTC"}
        for raw_line in tab_file.read_text(encoding="utf-8", errors="ignore").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) >= 3:
                tz = parts[2].strip()
                if tz and tz not in seen:
                    seen.add(tz)
                    zones.append(tz)
        if len(zones) > 1:
            return ["UTC", *sorted(zones[1:])]
    return list(FALLBACK_TIMEZONES)


def build_probe_payload(
    repo_root: Path,
    hardware: HardwareProfile | None = None,
    lsblk_json: str | None = None,
    mounts_text: str | None = None,
    nmcli_output: str | None = None,
    zoneinfo_dir: Path | None = None,
) -> dict[str, Any]:
    hw = hardware or detect_hardware()
    disks = list_candidate_disks(lsblk_json=lsblk_json, mounts_text=mounts_text)
    network = probe_network(nmcli_output=nmcli_output)
    catalog = load_app_catalog(repo_root)
    apps = [
        {
            "id": str(app.get("id", "")),
            "name": str(app.get("name", "")),
            "category": str(app.get("category", "")),
            "source": str(app.get("method", "")),
            "description": str(app.get("description", "")),
            "available": is_app_available(app),
        }
        for app in catalog
        if isinstance(app, dict) and app.get("id")
    ]
    return {
        "hardware": {
            "cpu_vendor": hw.cpu_vendor,
            "gpu_vendors": list(hw.gpu_vendors),
            "is_laptop": hw.is_laptop,
            "is_uefi": hw.is_uefi,
        },
        "disks": disks,
        "network": network,
        "timezones": list_timezones(zoneinfo_dir=zoneinfo_dir),
        "keymaps": list(DEFAULT_KEYMAPS),
        "apps": apps,
    }


def filter_opt_in_apps(
    requested_ids: list[str],
    catalog: list[dict[str, Any]],
) -> tuple[list[dict[str, Any]], list[dict[str, str]]]:
    by_id = {app["id"]: app for app in catalog if isinstance(app, dict) and "id" in app}
    selected: list[dict[str, Any]] = []
    skipped: list[dict[str, str]] = []
    seen: set[str] = set()

    for app_id in requested_ids:
        if app_id in seen:
            continue
        seen.add(app_id)
        app = by_id.get(app_id)
        if app is None:
            skipped.append({"id": app_id, "reason": "unknown app"})
            continue
        if not is_app_available(app):
            skipped.append({"id": app_id, "reason": "unavailable placeholder"})
            continue
        selected.append(app)

    return selected, skipped


def render_greetd_config() -> str:
    return (
        "[terminal]\n"
        "vt = 1\n"
        "\n"
        "[default_session]\n"
        'command = "niri -c /etc/greetd/niri.kdl -- quickshell -p /opt/veyra/shell/Greeter.qml"\n'
        'user = "greeter"\n'
    )


def render_greeter_niri_config() -> str:
    return (
        "layout {\n"
        "    gaps 0\n"
        '    background-color "#141414"\n'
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


def enable_multilib_in_pacman_conf(pacman_conf_text: str) -> str:
    lines = pacman_conf_text.splitlines()
    out: list[str] = []
    idx = 0
    already_enabled = any(line.strip() == "[multilib]" for line in lines)
    if already_enabled:
        return pacman_conf_text

    while idx < len(lines):
        if re.match(r"^\s*#\s*\[multilib\]\s*$", lines[idx]):
            out.append("[multilib]")
            if idx + 1 < len(lines) and re.match(r"^\s*#\s*Include\s*=", lines[idx + 1]):
                out.append(re.sub(r"^\s*#\s*", "", lines[idx + 1]))
                idx += 2
                continue
            idx += 1
            continue
        out.append(lines[idx])
        idx += 1

    return "\n".join(out) + "\n"


def set_pacman_parallel_downloads(
    pacman_conf_text: str,
    count: int = DEFAULT_PARALLEL_DOWNLOADS,
) -> str:
    lines = pacman_conf_text.splitlines()
    out: list[str] = []
    replaced = False
    for line in lines:
        if not replaced and re.match(r"^\s*#?\s*ParallelDownloads\s*=", line):
            out.append(f"ParallelDownloads = {count}")
            replaced = True
            continue
        out.append(line)

    if not replaced:
        inserted = False
        with_insert: list[str] = []
        for line in out:
            with_insert.append(line)
            if not inserted and line.strip() == "[options]":
                with_insert.append(f"ParallelDownloads = {count}")
                inserted = True
        if not inserted:
            with_insert.append(f"ParallelDownloads = {count}")
        out = with_insert

    return "\n".join(out) + "\n"


def set_pacman_disable_download_timeout(pacman_conf_text: str) -> str:
    lines = pacman_conf_text.splitlines()
    out: list[str] = []
    replaced = False
    for line in lines:
        if not replaced and re.match(r"^\s*#?\s*DisableDownloadTimeout\s*$", line):
            out.append("DisableDownloadTimeout")
            replaced = True
            continue
        out.append(line)

    if not replaced:
        inserted = False
        with_insert: list[str] = []
        for line in out:
            with_insert.append(line)
            if not inserted and line.strip() == "[options]":
                with_insert.append("DisableDownloadTimeout")
                inserted = True
        if not inserted:
            with_insert.append("DisableDownloadTimeout")
        out = with_insert

    return "\n".join(out) + "\n"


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


def build_pacstrap_pacman_conf(
    base_conf_text: str,
    repo_dir: Path | None = LOCAL_REPO_DIR,
    parallel_downloads: int = DEFAULT_PARALLEL_DOWNLOADS,
) -> str:
    updated = enable_multilib_in_pacman_conf(base_conf_text)
    updated = set_pacman_parallel_downloads(updated, parallel_downloads)
    updated = set_pacman_disable_download_timeout(updated)
    if repo_dir is None or "[veyra-local]" in updated:
        return updated
    section = (
        "\n[veyra-local]\n"
        "SigLevel = Optional TrustAll\n"
        f"Server = file://{repo_dir.as_posix()}\n"
    )
    return updated.rstrip("\n") + "\n" + section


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
        str(app["package"])
        for app in selected_apps
        if app.get("method") == "pacman" and app.get("package")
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


def _emit(callback: ProgressCallback | None, event: dict[str, Any]) -> None:
    if callback is not None:
        callback(event)


def _emit_step(callback: ProgressCallback | None, index: int, status: str) -> None:
    _emit(
        callback,
        {
            "type": "step",
            "index": index,
            "total": len(INSTALL_STEPS),
            "label": INSTALL_STEPS[index - 1],
            "status": status,
        },
    )


def _pick_error_line(lines: list[str]) -> str:
    error_pattern = re.compile(r"(?:error:|failed)", re.IGNORECASE)
    for line in reversed(lines):
        if error_pattern.search(line):
            return line
    if lines:
        return lines[-1]
    return "command exited with non-zero status"


def _format_command_error(cmd: list[str], rc: int, tail_lines: list[str]) -> str:
    prog = cmd[0] if cmd else "command"
    detail = _pick_error_line(tail_lines)
    msg = f"{prog} failed (exit {rc}): {detail}"
    if len(msg) > 200:
        return msg[:197] + "..."
    return msg


def _terminate_process_group(proc: subprocess.Popen[str]) -> None:
    if os.name != "nt":
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except OSError:
            pass
        try:
            proc.wait(timeout=3)
            return
        except subprocess.TimeoutExpired:
            pass
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            pass
    try:
        proc.kill()
    except OSError:
        pass


def _run_logged(
    cmd: list[str],
    progress_cb: ProgressCallback | None = None,
    timeout: float | None = None,
    env: dict[str, str] | None = None,
) -> None:
    tail: collections.deque[str] = collections.deque(maxlen=25)
    run_env = os.environ.copy() if env is None else dict(env)
    run_env.setdefault("PYTHONUNBUFFERED", "1")
    popen_kwargs: dict[str, Any] = {
        "stdin": subprocess.DEVNULL,
        "stdout": subprocess.PIPE,
        "stderr": subprocess.STDOUT,
        "text": True,
        "errors": "replace",
        "env": run_env,
    }
    if os.name != "nt":
        popen_kwargs["start_new_session"] = True
    proc = subprocess.Popen(cmd, **popen_kwargs)
    timed_out = threading.Event()
    timer: threading.Timer | None = None
    if timeout is not None and timeout > 0:
        def _on_timeout() -> None:
            timed_out.set()
            _terminate_process_group(proc)

        timer = threading.Timer(timeout, _on_timeout)
        timer.daemon = True
        timer.start()
    try:
        if proc.stdout is not None:
            for raw_line in proc.stdout:
                line = raw_line.strip()
                if not line:
                    continue
                tail.append(line)
                _emit(progress_cb, {"type": "log", "line": line})
            proc.stdout.close()
        rc = proc.wait()
    finally:
        if timer is not None:
            timer.cancel()
    if timed_out.is_set():
        prog = cmd[0] if cmd else "command"
        raise RuntimeError(f"{prog} timed out after {int(timeout)}s")
    if rc != 0:
        raise RuntimeError(_format_command_error(cmd, rc, list(tail)))


def _ensure_mirrorlist(
    mirrorlist_path: Path | None = None,
    progress_cb: ProgressCallback | None = None,
) -> bool:
    target = Path("/etc/pacman.d/mirrorlist") if mirrorlist_path is None else mirrorlist_path
    active_re = re.compile(r"^\s*Server\s*=\s*\S+")
    if target.is_file():
        content = target.read_text(encoding="utf-8", errors="replace")
        if any(active_re.match(line) for line in content.splitlines()):
            return False
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text("\n".join(DEFAULT_MIRRORS) + "\n", encoding="utf-8")
    _emit(progress_cb, {"type": "log", "line": f"Configured fallback Arch mirrors in {target}"})
    return True


def _ensure_pacman_keyring(
    progress_cb: ProgressCallback | None = None,
    pubring_path: Path | None = None,
) -> bool:
    target = Path("/etc/pacman.d/gnupg/pubring.gpg") if pubring_path is None else pubring_path
    if target.is_file():
        return False
    _emit(progress_cb, {"type": "log", "line": "Initializing host pacman keyring..."})
    _run_logged(["pacman-key", "--init"], progress_cb=progress_cb)
    _run_logged(["pacman-key", "--populate", "archlinux"], progress_cb=progress_cb)
    return True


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


def _configure_target_pacman_conf(mount_root: str) -> None:
    pacman_conf_path = Path(mount_root) / "etc" / "pacman.conf"
    if not pacman_conf_path.is_file():
        return
    original = pacman_conf_path.read_text(encoding="utf-8")
    updated = enable_multilib_in_pacman_conf(original)
    updated = set_pacman_parallel_downloads(updated, DEFAULT_PARALLEL_DOWNLOADS)
    updated = set_pacman_disable_download_timeout(updated)
    if updated != original:
        pacman_conf_path.write_text(updated, encoding="utf-8")


def _missing_pacman_packages(mount_root: str, packages: list[str]) -> list[str]:
    missing: list[str] = []
    for pkg in packages:
        probe = subprocess.run(
            ["arch-chroot", mount_root, "pacman", "-T", pkg],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            check=False,
        )
        if probe.returncode != 0:
            missing.append(pkg)
    return missing


def _run_pacman_with_retry(
    mount_root: str,
    packages: list[str],
    progress_cb: ProgressCallback | None = None,
    timeout: float | None = None,
) -> None:
    cmd = ["arch-chroot", mount_root, "pacman", "-Sy", "--needed", "--noconfirm", *packages]
    try:
        _run_logged(cmd, progress_cb=progress_cb, timeout=timeout)
    except RuntimeError:
        db_lock = Path(mount_root) / "var" / "lib" / "pacman" / "db.lck"
        if db_lock.exists():
            db_lock.unlink()
        _emit(progress_cb, {"type": "log", "line": "Retrying pacman download once..."})
        _run_logged(cmd, progress_cb=progress_cb, timeout=timeout)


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


def _install_opt_in_apps_in_chroot(
    mount_root: str,
    username: str,
    selected_apps: list[dict[str, Any]],
    progress_cb: ProgressCallback | None = None,
    timeout: float = OPT_IN_APP_TIMEOUT_SECONDS,
) -> None:
    if not selected_apps:
        return

    pacman_apps = [app for app in selected_apps if app.get("method") == "pacman" and app.get("package")]
    npm_apps = [app for app in selected_apps if app.get("method") == "npm" and app.get("package")]
    aur_apps = [app for app in selected_apps if app.get("method") == "aur" and app.get("package")]

    _configure_target_pacman_conf(mount_root)

    needed_pacman_pkgs = [str(app["package"]) for app in pacman_apps]
    if npm_apps:
        for pkg in ("nodejs", "npm"):
            if pkg not in needed_pacman_pkgs:
                needed_pacman_pkgs.append(pkg)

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


def execute_install_plan(
    plan: dict[str, Any],
    dry_run: bool = False,
    progress_cb: ProgressCallback | None = None,
) -> None:
    disk_plan: DiskPlan = plan["disk_plan_obj"]
    mount_root = plan["mount_root"]

    if dry_run:
        for idx in range(1, len(INSTALL_STEPS) + 1):
            _emit_step(progress_cb, idx, "running")
            _emit(progress_cb, {"type": "log", "line": f"[dry-run] {INSTALL_STEPS[idx - 1]}"})
            _emit_step(progress_cb, idx, "done")
        _emit(progress_cb, {"type": "done", "message": "Installation complete"})
        return

    _run_preflight_checks(plan)
    mounted = False

    try:
        _emit_step(progress_cb, 1, "running")
        execute_disk_plan(disk_plan, dry_run=False)
        mounted = True

        hw: HardwareProfile = plan["_hardware_obj"]
        real_uuid = _detect_root_uuid(
            disk_plan.root_partition,
            dry_run=False,
            override=plan.get("_root_uuid_override"),
        )
        esp_paths_override = plan.get("_esp_paths_override")
        bootloader = build_bootloader_config(
            root_uuid=real_uuid,
            efi_partition=disk_plan.efi_partition,
            mount_root=mount_root,
            microcode_image=hw.microcode_image,
            kernel_params=hw.kernel_params,
            esp_root=Path(f"{mount_root}/boot") if esp_paths_override is None else None,
            existing_esp_paths=esp_paths_override,
            is_uefi=hw.is_uefi,
            mode=disk_plan.mode,
            target_disk=disk_plan.target_disk,
        )
        _apply_bootloader_to_plan(plan, bootloader)
        _emit(progress_cb, {"type": "log", "line": f"Detected root Btrfs UUID: {real_uuid}"})
        _emit_step(progress_cb, 1, "done")

        _emit_step(progress_cb, 2, "running")
        live_sfs = _find_live_squashfs()
        if live_sfs is not None:
            _install_base_system_offline(
                mount_root=mount_root,
                sfs_path=live_sfs,
                hw=hw,
                progress_cb=progress_cb,
            )
        else:
            _ensure_mirrorlist(progress_cb=progress_cb)
            _ensure_pacman_keyring(progress_cb=progress_cb)
            local_repo_dir = Path(plan.get("_local_repo_dir") or str(LOCAL_REPO_DIR))
            local_repo_db = local_repo_dir / LOCAL_REPO_DB_NAME
            temp_pacman_conf: Path | None = None
            try:
                host_conf = Path("/etc/pacman.conf")
                base_text = host_conf.read_text(encoding="utf-8") if host_conf.is_file() else ""
                repo_dir_arg = local_repo_dir if local_repo_db.is_file() else None
                conf_text = build_pacstrap_pacman_conf(base_text, repo_dir=repo_dir_arg)
                with tempfile.NamedTemporaryFile(mode="w", suffix=".conf", delete=False, encoding="utf-8") as tmp:
                    tmp.write(conf_text)
                    temp_pacman_conf = Path(tmp.name)
                pacstrap_cmd = ["pacstrap", "-K", "-C", str(temp_pacman_conf), mount_root, *plan["pacstrap_packages"]]
                _run_logged(pacstrap_cmd, progress_cb=progress_cb)
            finally:
                if temp_pacman_conf is not None and temp_pacman_conf.exists():
                    temp_pacman_conf.unlink()
        _emit_step(progress_cb, 2, "done")

        _emit_step(progress_cb, 3, "running")
        fstab_proc = subprocess.run(
            plan["genfstab_command"],
            capture_output=True,
            text=True,
            check=True,
        )
        fstab_path = Path(mount_root) / "etc" / "fstab"
        fstab_path.parent.mkdir(parents=True, exist_ok=True)
        cleaned_fstab = strip_fstab_subvolid(fstab_proc.stdout)
        with fstab_path.open("a", encoding="utf-8") as handle:
            handle.write(cleaned_fstab)
        _emit_step(progress_cb, 3, "done")

        _emit_step(progress_cb, 4, "running")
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
            mk_text = mkinitcpio_path.read_text(encoding="utf-8")
            mk_text = configure_mkinitcpio_fast_compression(mk_text)
            if "nvidia" in hw.gpu_vendors:
                mk_text = add_mkinitcpio_modules(mk_text, NVIDIA_KMS_MODULES)
            mkinitcpio_path.write_text(mk_text, encoding="utf-8")
        _emit_step(progress_cb, 4, "done")

        _emit_step(progress_cb, 5, "running")
        for cmd in plan["bootloader"]["install_commands"]:
            _run_logged(cmd, progress_cb=progress_cb)
        _emit_step(progress_cb, 5, "done")

        _emit_step(progress_cb, 6, "running")
        password = str(plan.get("_password") or "")
        for cmd in plan["chroot_commands"]:
            if len(cmd) >= 4 and cmd[2] == "hwclock":
                subprocess.run(cmd, stdin=subprocess.DEVNULL, check=False)
                continue
            _run_logged(cmd, progress_cb=progress_cb)
            if len(cmd) >= 3 and cmd[2] == "useradd" and password:
                set_chroot_passwords(mount_root, plan["username"], password)
        _emit_step(progress_cb, 6, "done")

        _emit_step(progress_cb, 7, "running")
        _install_opt_in_apps_in_chroot(
            mount_root=mount_root,
            username=plan["username"],
            selected_apps=plan["selected_apps"],
            progress_cb=progress_cb,
        )
        _emit_step(progress_cb, 7, "done")

        _emit_step(progress_cb, 8, "running")
        _emit_step(progress_cb, 8, "done")
        _emit(progress_cb, {"type": "done", "message": "Installation complete"})
    finally:
        if mounted:
            _cleanup_mount(mount_root)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="veyra-install", description="Veyra Linux installer")
    parser.add_argument("--config", type=Path, default=None, help="Path to JSON install plan")
    parser.add_argument("--apply-config", type=Path, default=None, help="Apply install config JSON")
    parser.add_argument("--dry-run", action="store_true", help="Print install plan without modifying disks")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit install plan as JSON")
    parser.add_argument("--json-progress", action="store_true", help="Emit newline-delimited JSON progress events")
    parser.add_argument("--probe-json", action="store_true", help="Probe hardware, disks, network, and apps as JSON")
    parser.add_argument("--wifi-scan", action="store_true", help="Scan Wi-Fi networks as JSON")
    parser.add_argument("--wifi-connect", type=str, default=None, help="Connect to a Wi-Fi SSID and output JSON")
    parser.add_argument("--wifi-password", type=str, default="", help="Password for --wifi-connect")
    parser.add_argument("--wifi-password-stdin", action="store_true", help="Read Wi-Fi password from stdin")
    parser.add_argument("--tui", action="store_true", help="Launch interactive TUI installer")
    parser.add_argument("--repo-root", type=Path, default=REPO_ROOT_DEFAULT, help="Path to Veyra repository root")
    return parser.parse_args(argv)


def _json_progress_emitter(event: dict[str, Any]) -> None:
    print(json.dumps(event), flush=True)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    repo_root = args.repo_root.resolve()

    if args.probe_json:
        payload = build_probe_payload(repo_root=repo_root)
        print(json.dumps(payload))
        return 0

    if args.wifi_scan:
        print(json.dumps(scan_wifi()))
        return 0

    if args.wifi_connect is not None:
        password = args.wifi_password
        if args.wifi_password_stdin:
            password = sys.stdin.readline().rstrip("\r\n")
        result = connect_wifi(args.wifi_connect, password)
        print(json.dumps(result))
        return 0 if result.get("ok") else 1

    config_path = args.apply_config or args.config
    if config_path is not None:
        try:
            config = json.loads(config_path.read_text(encoding="utf-8"))
            plan = build_install_plan(config=config, repo_root=repo_root, dry_run=args.dry_run)
        except Exception as exc:
            if args.json_progress:
                _json_progress_emitter({"type": "error", "message": str(exc)})
                return 1
            raise

        if args.json_progress:
            try:
                execute_install_plan(plan, dry_run=args.dry_run, progress_cb=_json_progress_emitter)
                return 0
            except Exception as exc:
                _json_progress_emitter({"type": "error", "message": str(exc)})
                return 1

        if args.dry_run:
            if args.as_json:
                print(json.dumps(_serializable_plan(plan), indent=2))
            else:
                print(format_install_plan(plan), end="")
            return 0

        execute_install_plan(plan, dry_run=False)
        print("Veyra Linux installation complete. Reboot to enter Limine.")
        return 0

    catalog = load_app_catalog(repo_root)
    if args.dry_run:
        config = run_tui_wizard(catalog=catalog, dry_run=True)
        if config is None:
            return 0
        plan = build_install_plan(config=config, repo_root=repo_root, dry_run=True)
        if args.as_json:
            print(json.dumps(_serializable_plan(plan), indent=2))
        else:
            print(format_install_plan(plan), end="")
        return 0

    executed_in_tui = False

    def _tui_runner(cfg: dict[str, Any], on_event: ProgressCallback) -> None:
        nonlocal executed_in_tui
        plan_obj = build_install_plan(config=cfg, repo_root=repo_root, dry_run=False)
        execute_install_plan(plan_obj, dry_run=False, progress_cb=on_event)
        executed_in_tui = True

    config = run_tui_wizard(catalog=catalog, dry_run=False, install_runner=_tui_runner)
    if config is None:
        return 0

    if not executed_in_tui:
        plan = build_install_plan(config=config, repo_root=repo_root, dry_run=False)
        execute_install_plan(plan, dry_run=False)
        print("Veyra Linux installation complete. Reboot to enter Limine.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
