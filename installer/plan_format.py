from __future__ import annotations

import shlex
from typing import Any


def _serializable_plan(plan: dict[str, Any]) -> dict[str, Any]:
    return {
        key: value
        for key, value in plan.items()
        if key != "disk_plan_obj" and not key.startswith("_")
    }


def _format_commands(commands: list[list[str]]) -> list[str]:
    return [f"  {shlex.join(cmd)}" for cmd in commands]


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
        *_format_commands(disk["commands"]),
        "",
        f"--- Pacstrap ({len(plan['pacstrap_packages'])} packages) ---",
        f"  {shlex.join(plan['pacstrap_command'])}",
        f"  {shlex.join(plan['genfstab_command'])}",
        "",
        "--- Bootloader (Limine) ---",
        *_format_commands(plan["bootloader"]["install_commands"]),
        "",
        plan["bootloader"]["limine_conf"].rstrip("\n"),
        "",
        "--- Generated Config Files ---",
        *(f"  write {path}" for path in sorted(plan["files_to_write"])),
        "",
        "--- Chroot & System Setup ---",
        *_format_commands(plan["chroot_commands"]),
        "",
        "--- Opt-in Apps ---",
    ]
    selected_ids = [app["id"] for app in plan["selected_apps"]]
    lines.append(f"  Selected : {', '.join(selected_ids) if selected_ids else 'none'}")
    if plan["skipped_apps"]:
        skipped_text = ", ".join(f"{item['id']} ({item['reason']})" for item in plan["skipped_apps"])
        lines.append(f"  Skipped  : {skipped_text}")

    return "\n".join(lines) + "\n"
