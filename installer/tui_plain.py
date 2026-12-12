from __future__ import annotations

import getpass
from typing import Any, Callable

from installer.disk_probe import list_candidate_disks
from installer.hardware import HardwareProfile, detect_hardware

InputFn = Callable[[str], str]
OutputFn = Callable[[str], None]
InstallRunnerFn = Callable[[dict[str, Any], Callable[[dict[str, Any]], None]], None]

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


def _prompt(
    label: str,
    default: str = "",
    input_fn: InputFn = input,
    required: bool = False,
) -> str:
    suffix = f" [{default}]" if default else ""
    while True:
        raw = input_fn(f"{label}{suffix}: ").strip()
        value = raw or default
        if value or not required:
            return value


def _prompt_choice(
    label: str,
    choices: list[tuple[str, str]],
    default_index: int = 0,
    input_fn: InputFn = input,
    output_fn: OutputFn = print,
) -> str:
    output_fn(f"\n{label}")
    for idx, (_, title) in enumerate(choices, start=1):
        marker = "*" if idx - 1 == default_index else " "
        output_fn(f"  [{idx}] {marker} {title}")
    while True:
        raw = input_fn(f"Select [1-{len(choices)}] (default {default_index + 1}): ").strip()
        if not raw:
            return choices[default_index][0]
        if raw.isdigit():
            pos = int(raw) - 1
            if 0 <= pos < len(choices):
                return choices[pos][0]
        output_fn("Invalid selection.")


def _plain_step_disk(input_fn: InputFn, output_fn: OutputFn) -> dict[str, Any]:
    output_fn("\n=== Step 1/5: Disk & Partitioning ===")
    disks = list_candidate_disks()
    if disks:
        output_fn("Detected candidate disks:")
        for dev in disks:
            output_fn(f"  {dev['path']:<16} {dev['size']:<8} {dev['model']}")
            for part in dev.get("partitions", []):
                output_fn(f"    {part['path']:<14} {part['size']:<8} {part['fstype'] or '-'}")

    mode = _prompt_choice(
        "Install mode:",
        [
            ("dual-boot", "Dual-boot safe (reuse existing ESP, format only target root as Btrfs)"),
            ("full-disk", "Full disk (erase disk, create 1G FAT32 ESP + Btrfs root)"),
        ],
        default_index=0,
        input_fn=input_fn,
        output_fn=output_fn,
    )

    if mode == "dual-boot":
        efi_partition = _prompt("Existing EFI System Partition", "/dev/nvme0n1p1", input_fn, required=True)
        root_partition = _prompt(
            "Target root partition (will be formatted Btrfs)",
            "/dev/nvme0n1p5",
            input_fn,
            required=True,
        )
        return {
            "mode": "dual-boot",
            "target_disk": "",
            "efi_partition": efi_partition,
            "root_partition": root_partition,
        }

    default_disk = disks[0]["path"] if disks else "/dev/nvme0n1"
    target_disk = _prompt("Target disk (ALL DATA WILL BE ERASED)", default_disk, input_fn, required=True)
    return {
        "mode": "full-disk",
        "target_disk": target_disk,
        "efi_partition": "",
        "root_partition": "",
    }


def _plain_step_system(input_fn: InputFn, output_fn: OutputFn, dry_run: bool) -> dict[str, Any]:
    output_fn("\n=== Step 2/5: System & User ===")
    hostname = _prompt("Hostname", "veyra", input_fn, required=True)
    username = _prompt("Username", "veyra", input_fn, required=True)
    password = ""
    if not dry_run and input_fn is input:
        password = getpass.getpass("User password (leave blank to set later): ")
    timezone = _prompt("Timezone", "UTC", input_fn, required=True)
    locale = _prompt("Locale", "en_US.UTF-8", input_fn, required=True)
    keymap = _prompt("Keymap", "us", input_fn, required=True)
    return {
        "hostname": hostname,
        "username": username,
        "password": password,
        "timezone": timezone,
        "locale": locale,
        "keymap": keymap,
    }


def _plain_step_hardware(hardware: HardwareProfile, input_fn: InputFn, output_fn: OutputFn) -> None:
    output_fn("\n=== Step 3/5: Hardware & Drivers ===")
    output_fn(f"  Firmware   : {'UEFI' if hardware.is_uefi else 'BIOS'}")
    output_fn(f"  CPU vendor : {hardware.cpu_vendor} ({hardware.microcode_package or 'none'})")
    output_fn(f"  GPU vendor : {', '.join(hardware.gpu_vendors) if hardware.gpu_vendors else 'none detected'}")
    output_fn(f"  Laptop     : {'yes' if hardware.is_laptop else 'no'}")
    output_fn(f"  Packages   : {', '.join(hardware.packages) if hardware.packages else 'none'}")
    if hardware.env_vars:
        env_summary = ", ".join(f"{k}={v}" for k, v in hardware.env_vars.items())
        output_fn(f"  Wayland env: {env_summary}")
    input_fn("Press Enter to continue...")


def _plain_step_apps(
    catalog: list[dict[str, Any]],
    input_fn: InputFn,
    output_fn: OutputFn,
) -> list[str]:
    output_fn("\n=== Step 4/5: Opt-in Apps (0 selected by default) ===")
    selected: set[str] = set()

    while True:
        output_fn("")
        for idx, app in enumerate(catalog, start=1):
            available = is_app_available(app)
            if not available:
                marker = "X"
                note = " [unavailable]"
            elif app["id"] in selected:
                marker = "*"
                note = ""
            else:
                marker = " "
                note = ""
            output_fn(
                f"  [{idx:>2}] [{marker}] {app['name']:<16} ({app['category']}, {app['method']}){note}"
            )
        output_fn("Enter app number(s) separated by spaces to toggle, or press Enter to continue.")
        raw = input_fn("Selection: ").strip()
        if not raw:
            break
        for token in raw.split():
            if not token.isdigit():
                output_fn(f"Ignored invalid entry: {token}")
                continue
            pos = int(token) - 1
            if not (0 <= pos < len(catalog)):
                output_fn(f"Out of range: {token}")
                continue
            app = catalog[pos]
            if not is_app_available(app):
                output_fn(f"{app['name']} ({app['id']}) is unavailable and cannot be selected.")
                continue
            app_id = app["id"]
            if app_id in selected:
                selected.remove(app_id)
            else:
                selected.add(app_id)

    return [app["id"] for app in catalog if app["id"] in selected]


def run_plain_wizard(
    catalog: list[dict[str, Any]],
    hardware: HardwareProfile | None = None,
    dry_run: bool = False,
    input_fn: InputFn = input,
    output_fn: OutputFn = print,
) -> dict[str, Any] | None:
    detected = hardware or detect_hardware()
    output_fn("Veyra Linux Installer")
    output_fn("Keyboard-driven Btrfs + Snapper + Limine setup")

    disk_cfg = _plain_step_disk(input_fn, output_fn)
    sys_cfg = _plain_step_system(input_fn, output_fn, dry_run=dry_run)
    _plain_step_hardware(detected, input_fn, output_fn)
    selected_apps = _plain_step_apps(catalog, input_fn, output_fn)

    config: dict[str, Any] = {
        **disk_cfg,
        **sys_cfg,
        "apps": selected_apps,
    }

    output_fn("\n=== Step 5/5: Summary Confirmation ===")
    output_fn(f"  Mode       : {config['mode']}")
    if config["mode"] == "dual-boot":
        output_fn(f"  ESP        : {config['efi_partition']} (reused, not formatted)")
        output_fn(f"  Root       : {config['root_partition']} (Btrfs)")
    else:
        output_fn(f"  Target disk: {config['target_disk']} (1G FAT32 ESP + Btrfs root)")
    output_fn(f"  Hostname   : {config['hostname']}")
    output_fn(f"  Username   : {config['username']} (shell: /usr/bin/fish)")
    output_fn(f"  Timezone   : {config['timezone']}")
    output_fn(f"  Locale     : {config['locale']}")
    output_fn(f"  Keymap     : {config['keymap']}")
    output_fn(f"  Opt-in apps: {', '.join(selected_apps) if selected_apps else 'none'}")

    confirm = _prompt("Proceed with install? (yes/no)", "no", input_fn).lower()
    if confirm not in ("y", "yes"):
        output_fn("Installation cancelled.")
        return None
    return config
