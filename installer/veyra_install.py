#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import shlex
import subprocess
import sys
from pathlib import Path
from typing import Any

REPO_ROOT_DEFAULT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT_DEFAULT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT_DEFAULT))

from installer.bootloader import BootloaderConfig, build_bootloader_config
from installer.disk import DiskPlan, build_disk_plan, execute_disk_plan
from installer.hardware import HardwareProfile, detect_hardware
from installer.tui import is_app_available, run_tui_wizard

ENABLED_SERVICES: tuple[str, ...] = (
    "NetworkManager",
    "bluetooth",
    "power-profiles-daemon",
    "greetd",
    "snapper-timeline.timer",
    "snapper-cleanup.timer",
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
        'command = "niri -- quickshell -p /opt/veyra/shell/greeter/greeter.qml"\n'
        'user = "greeter"\n'
    )


def _merge_packages(base_packages: list[str], hardware_packages: tuple[str, ...]) -> list[str]:
    merged: list[str] = []
    seen: set[str] = set()
    for pkg in (*base_packages, *hardware_packages):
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
        )
    return detect_hardware()


def _detect_root_uuid(root_partition: str, dry_run: bool, override: str | None = None) -> str:
    if override:
        return override
    if dry_run:
        return "00000000-0000-4000-8000-000000000000"
    proc = subprocess.run(
        ["blkid", "-s", "UUID", "-o", "value", root_partition],
        capture_output=True,
        text=True,
        check=True,
    )
    return proc.stdout.strip()


def build_install_plan(
    config: dict[str, Any],
    repo_root: Path,
    hardware: HardwareProfile | None = None,
    existing_esp_paths: list[str] | None = None,
    dry_run: bool = True,
) -> dict[str, Any]:
    mount_root = str(config.get("mount_root") or "/mnt").rstrip("/") or "/mnt"
    mode = str(config.get("mode") or "dual-boot")
    target_disk = str(config.get("target_disk") or "")
    efi_partition = str(config.get("efi_partition") or "")
    root_partition = str(config.get("root_partition") or "")
    hostname = str(config.get("hostname") or "veyra")
    username = str(config.get("username") or "veyra")
    timezone = str(config.get("timezone") or "UTC")
    locale = str(config.get("locale") or "en_US.UTF-8")
    keymap = str(config.get("keymap") or "us")
    requested_apps = [str(item) for item in (config.get("apps") or [])]
    enable_home_snapshots = bool(config.get("home_snapshots", True))

    hw = _resolve_hardware(config, hardware)
    base_packages = load_base_packages(repo_root)
    catalog = load_app_catalog(repo_root)
    selected_apps, skipped_apps = filter_opt_in_apps(requested_apps, catalog)
    pacstrap_packages = _merge_packages(base_packages, hw.packages)

    disk_plan: DiskPlan = build_disk_plan(
        mode=mode,
        target_disk=target_disk,
        efi_partition=efi_partition,
        root_partition=root_partition,
        mount_root=mount_root,
        enable_home_snapshots=enable_home_snapshots,
    )

    root_uuid = _detect_root_uuid(
        disk_plan.root_partition,
        dry_run=dry_run,
        override=config.get("root_uuid"),
    )

    esp_paths = existing_esp_paths
    if esp_paths is None and isinstance(config.get("esp_paths"), list):
        esp_paths = [str(item) for item in config["esp_paths"]]

    bootloader: BootloaderConfig = build_bootloader_config(
        root_uuid=root_uuid,
        efi_partition=disk_plan.efi_partition,
        mount_root=mount_root,
        microcode_image=hw.microcode_image,
        kernel_params=hw.kernel_params,
        esp_root=Path(f"{mount_root}/boot") if not dry_run and esp_paths is None else None,
        existing_esp_paths=esp_paths,
    )

    pacstrap_cmd = ["pacstrap", "-K", mount_root, *pacstrap_packages]
    genfstab_cmd = ["sh", "-c", f"genfstab -U {shlex.quote(mount_root)} >> {shlex.quote(mount_root + '/etc/fstab')}"]

    greetd_config = render_greetd_config()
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
        ["arch-chroot", mount_root, "ln", "-sf", f"/usr/share/zoneinfo/{timezone}", "/etc/localtime"],
        ["arch-chroot", mount_root, "hwclock", "--systohc"],
        ["arch-chroot", mount_root, "sed", "-i", f"s/^#\\({locale}\\)/\\1/", "/etc/locale.gen"],
        ["arch-chroot", mount_root, "locale-gen"],
        ["arch-chroot", mount_root, "useradd", "-m", "-G", "wheel", "-s", "/usr/bin/fish", username],
        ["arch-chroot", mount_root, "chmod", "440", "/etc/sudoers.d/10-wheel"],
        ["arch-chroot", mount_root, "chmod", "755", "/usr/local/bin/limine-snapper-sync"],
        ["arch-chroot", mount_root, "systemctl", "enable", *ENABLED_SERVICES],
        ["mkdir", "-p", f"{mount_root}/opt/veyra", f"{mount_root}/usr/local/bin"],
        ["cp", "-a", f"{repo_root}/.", f"{mount_root}/opt/veyra/"],
        ["ln", "-sfn", "/opt/veyra/cli/veyra", f"{mount_root}/usr/local/bin/veyra"],
        ["arch-chroot", mount_root, "su", "-", username, "-c", "veyra apply"],
    ]

    for app in selected_apps:
        chroot_commands.append(
            ["arch-chroot", mount_root, "su", "-", username, "-c", f"veyra apps install {shlex.quote(app['id'])}"]
        )

    return {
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
        "bootloader": {
            "limine_conf": bootloader.limine_conf,
            "snapper_sync_script": bootloader.snapper_sync_script,
            "pacman_hook": bootloader.pacman_hook,
            "install_commands": [list(cmd) for cmd in bootloader.install_commands],
            "detected_os_entries": [
                {"name": entry.name, "protocol": entry.protocol, "path": entry.path}
                for entry in bootloader.detected_os_entries
            ],
        },
        "files_to_write": files_to_write,
        "chroot_commands": chroot_commands,
        "enabled_services": list(ENABLED_SERVICES),
        "selected_apps": selected_apps,
        "skipped_apps": skipped_apps,
    }


def _serializable_plan(plan: dict[str, Any]) -> dict[str, Any]:
    return {key: value for key, value in plan.items() if key != "disk_plan_obj"}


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


def execute_install_plan(plan: dict[str, Any], dry_run: bool = False) -> None:
    disk_plan: DiskPlan = plan["disk_plan_obj"]
    execute_disk_plan(disk_plan, dry_run=dry_run)
    if dry_run:
        return

    subprocess.run(plan["pacstrap_command"], check=True)
    subprocess.run(plan["genfstab_command"], check=True)

    for cmd in plan["bootloader"]["install_commands"]:
        subprocess.run(cmd, check=True)

    for file_path, content in plan["files_to_write"].items():
        target = Path(file_path)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")

    for cmd in plan["chroot_commands"]:
        subprocess.run(cmd, check=True)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="veyra-install", description="Veyra Linux TUI installer")
    parser.add_argument("--config", type=Path, default=None, help="Path to JSON install plan")
    parser.add_argument("--dry-run", action="store_true", help="Print install plan without modifying disks")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit install plan as JSON")
    parser.add_argument("--repo-root", type=Path, default=REPO_ROOT_DEFAULT, help="Path to Veyra repository root")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    repo_root = args.repo_root.resolve()

    if args.config is not None:
        config = json.loads(args.config.read_text(encoding="utf-8"))
    else:
        catalog = load_app_catalog(repo_root)
        config = run_tui_wizard(catalog=catalog, dry_run=args.dry_run)
        if config is None:
            return 0

    plan = build_install_plan(config=config, repo_root=repo_root, dry_run=args.dry_run)

    if args.dry_run:
        if args.as_json:
            print(json.dumps(_serializable_plan(plan), indent=2))
        else:
            print(format_install_plan(plan), end="")
        return 0

    execute_install_plan(plan, dry_run=False)
    print("Veyra Linux installation complete. Reboot to enter Limine.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
