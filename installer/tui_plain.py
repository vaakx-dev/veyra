from __future__ import annotations

import getpass
from typing import Any

from installer.disk_probe import list_candidate_disks
from installer.hardware import HardwareProfile, detect_hardware
from installer.tui_common import (
    DEFAULT_KEYMAPS,
    DEFAULT_TIMEZONES,
    InputFn,
    InstallRunnerFn,
    OutputFn,
    detect_disk_defaults,
    format_app_row,
    format_disk_lines,
    format_hardware_lines,
    format_review_lines,
    is_app_available,
    selected_app_ids,
)

__all__ = [
    "DEFAULT_KEYMAPS",
    "DEFAULT_TIMEZONES",
    "InputFn",
    "InstallRunnerFn",
    "OutputFn",
    "is_app_available",
    "run_plain_wizard",
]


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
    default_disk, default_efi, default_root = detect_disk_defaults(disks)
    if disks:
        output_fn("Detected candidate disks:")
        for line in format_disk_lines(disks):
            output_fn(line)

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
        efi_partition = _prompt("Existing EFI System Partition", default_efi, input_fn, required=True)
        root_partition = _prompt(
            "Target root partition (will be formatted Btrfs)",
            default_root,
            input_fn,
            required=True,
        )
        return {
            "mode": "dual-boot",
            "target_disk": "",
            "efi_partition": efi_partition,
            "root_partition": root_partition,
        }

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
    return {
        "hostname": hostname,
        "username": username,
        "password": password,
        "timezone": _prompt("Timezone", "UTC", input_fn, required=True),
        "locale": _prompt("Locale", "en_US.UTF-8", input_fn, required=True),
        "keymap": _prompt("Keymap", "us", input_fn, required=True),
    }


def _plain_step_hardware(hardware: HardwareProfile, input_fn: InputFn, output_fn: OutputFn) -> None:
    output_fn("\n=== Step 3/5: Hardware & Drivers ===")
    for line in format_hardware_lines(hardware, plain=True):
        output_fn(line)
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
            row = format_app_row(
                app,
                selected,
                unavailable_box="[X]",
                selected_box="[*]",
                unselected_box="[ ]",
                name_width=16,
            )
            output_fn(f"  [{idx:>2}] {row}")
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
            selected.symmetric_difference_update({app["id"]})

    return selected_app_ids(catalog, selected)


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

    config: dict[str, Any] = {**disk_cfg, **sys_cfg, "apps": selected_apps}

    output_fn("\n=== Step 5/5: Summary Confirmation ===")
    for line in format_review_lines(config):
        output_fn(f"  {line}")

    confirm = _prompt("Proceed with install? (yes/no)", "no", input_fn).lower()
    if confirm not in ("y", "yes"):
        output_fn("Installation cancelled.")
        return None
    return config
