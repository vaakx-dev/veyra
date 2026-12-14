from __future__ import annotations

from typing import Any, Callable

from installer.hardware import HardwareProfile

InputFn = Callable[[str], str]
OutputFn = Callable[[str], None]
InstallRunnerFn = Callable[[dict[str, Any], Callable[[dict[str, Any]], None]], None]

DEFAULT_DISK = "/dev/nvme0n1"
DEFAULT_EFI_PARTITION = "/dev/nvme0n1p1"
DEFAULT_ROOT_PARTITION = "/dev/nvme0n1p5"

DEFAULT_KEYMAPS: tuple[str, ...] = ("us", "gb", "de", "fr", "es", "jp", "dvorak", "colemak")
DEFAULT_TIMEZONES: tuple[str, ...] = (
    "UTC",
    "America/New_York",
    "America/Chicago",
    "America/Denver",
    "America/Los_Angeles",
    "Europe/London",
    "Europe/Berlin",
    "Europe/Paris",
    "Asia/Tokyo",
    "Australia/Sydney",
)


def is_app_available(app: dict[str, Any]) -> bool:
    return app.get("method") != "placeholder" and app.get("status") != "unavailable"


def selected_app_ids(catalog: list[dict[str, Any]], selected: set[str]) -> list[str]:
    return [app["id"] for app in catalog if app["id"] in selected]


def detect_disk_defaults(disks: list[dict[str, Any]]) -> tuple[str, str, str]:
    default_disk = disks[0]["path"] if disks else DEFAULT_DISK
    default_efi = DEFAULT_EFI_PARTITION
    default_root = DEFAULT_ROOT_PARTITION
    if disks and disks[0].get("partitions"):
        parts = disks[0]["partitions"]
        vfat_parts = [p for p in parts if str(p.get("fstype", "")).lower() in ("vfat", "fat32")]
        default_efi = vfat_parts[0]["path"] if vfat_parts else parts[0]["path"]
        if len(parts) > 1:
            default_root = parts[-1]["path"]
    return default_disk, default_efi, default_root


def build_initial_wizard_state(disks: list[dict[str, Any]]) -> dict[str, Any]:
    default_disk, default_efi, default_root = detect_disk_defaults(disks)
    return {
        "mode": "dual-boot",
        "target_disk": default_disk,
        "efi_partition": default_efi,
        "root_partition": default_root,
        "hostname": "veyra",
        "username": "veyra",
        "password": "",
        "password_confirm": "",
        "timezone": "UTC",
        "locale": "en_US.UTF-8",
        "keymap": "us",
        "apps": set(),
    }


def build_wizard_config(state: dict[str, Any], catalog: list[dict[str, Any]]) -> dict[str, Any]:
    mode = state["mode"]
    return {
        "mode": mode,
        "target_disk": state["target_disk"] if mode == "full-disk" else "",
        "efi_partition": state["efi_partition"] if mode == "dual-boot" else "",
        "root_partition": state["root_partition"] if mode == "dual-boot" else "",
        "hostname": state["hostname"],
        "username": state["username"],
        "password": state["password"],
        "timezone": state["timezone"],
        "locale": state["locale"],
        "keymap": state["keymap"],
        "apps": selected_app_ids(catalog, state["apps"]),
    }


def format_disk_lines(disks: list[dict[str, Any]], *, include_transport: bool = False) -> list[str]:
    lines: list[str] = []
    for disk in disks:
        if include_transport:
            lines.append(f"  {disk['path']:<14} {disk['size']:<8} {disk['transport']:<6} {disk['model']}")
        else:
            lines.append(f"  {disk['path']:<16} {disk['size']:<8} {disk['model']}")
        for part in disk.get("partitions", []):
            fstype = part["fstype"] or "-"
            if include_transport:
                lines.append(f"    {part['path']:<12} {part['size']:<8} {fstype:<8} {part['label']}")
            else:
                lines.append(f"    {part['path']:<14} {part['size']:<8} {fstype}")
    return lines


def format_hardware_lines(hardware: HardwareProfile, *, plain: bool = False) -> list[str]:
    gpu_text = ", ".join(hardware.gpu_vendors) if hardware.gpu_vendors else "none detected"
    if plain:
        lines = [
            f"  Firmware   : {'UEFI' if hardware.is_uefi else 'BIOS'}",
            f"  CPU vendor : {hardware.cpu_vendor} ({hardware.microcode_package or 'none'})",
            f"  GPU vendor : {gpu_text}",
            f"  Laptop     : {'yes' if hardware.is_laptop else 'no'}",
            f"  Packages   : {', '.join(hardware.packages) if hardware.packages else 'none'}",
        ]
        if hardware.env_vars:
            env_summary = ", ".join(f"{k}={v}" for k, v in hardware.env_vars.items())
            lines.append(f"  Wayland env: {env_summary}")
        return lines
    return [
        f"Firmware : {'UEFI' if hardware.is_uefi else 'BIOS'}",
        f"CPU      : {hardware.cpu_vendor} ({hardware.microcode_package or 'none'})",
        f"GPU      : {gpu_text}",
        f"Chassis  : {'Laptop' if hardware.is_laptop else 'Desktop'}",
        f"Drivers  : {', '.join(hardware.packages) if hardware.packages else 'base only'}",
    ]


def format_app_row(
    app: dict[str, Any],
    selected: set[str],
    *,
    unavailable_box: str,
    selected_box: str,
    unselected_box: str,
    name_width: int,
) -> str:
    if not is_app_available(app):
        box = unavailable_box
        note = " [unavailable]"
    elif app["id"] in selected:
        box = selected_box
        note = ""
    else:
        box = unselected_box
        note = ""
    return f"{box} {app['name']:<{name_width}} ({app['category']}, {app['method']}){note}"


def format_review_lines(
    config: dict[str, Any],
    *,
    hardware: HardwareProfile | None = None,
    include_password: bool = False,
) -> list[str]:
    apps = config["apps"]
    lines = [f"Mode       : {config['mode']}"]
    if hardware is not None:
        target = (
            f"ESP {config['efi_partition']} + Root {config['root_partition']}"
            if config["mode"] == "dual-boot"
            else f"ERASE {config['target_disk']}"
        )
        lines.append(f"Target     : {target}")
        lines.append(f"Firmware   : {'UEFI' if hardware.is_uefi else 'BIOS'}")
    elif config["mode"] == "dual-boot":
        lines.append(f"ESP        : {config['efi_partition']} (reused, not formatted)")
        lines.append(f"Root       : {config['root_partition']} (Btrfs)")
    else:
        lines.append(f"Target disk: {config['target_disk']} (1G FAT32 ESP + Btrfs root)")

    lines.append(f"Hostname   : {config['hostname']}")
    lines.append(f"Username   : {config['username']} (shell: /usr/bin/fish)")
    if include_password:
        lines.append(f"Password   : {'set' if config['password'] else 'not set'}")
    lines.extend(
        [
            f"Timezone   : {config['timezone']}",
            f"Locale     : {config['locale']}",
            f"Keymap     : {config['keymap']}",
            f"Opt-in apps: {', '.join(apps) if apps else 'none'}",
        ]
    )
    return lines
