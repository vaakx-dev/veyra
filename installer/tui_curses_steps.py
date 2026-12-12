from __future__ import annotations

from typing import Any

try:
    import curses
except ImportError:
    curses = None

from installer.network import connect_wifi, probe_network, scan_wifi
from installer.tui_plain import is_app_available


def step_welcome(wizard: Any) -> int:
    while True:
        y, x, _, w = wizard._frame("Welcome & Hardware", "Enter: Next   q: Quit")
        lines = [
            "Minimal monochrome Arch-based workstation with Niri + Quickshell.",
            "Btrfs subvolumes, Snapper snapshots, and Limine bootloader.",
            "",
            f"Firmware : {'UEFI' if wizard.hardware.is_uefi else 'BIOS'}",
            f"CPU      : {wizard.hardware.cpu_vendor} ({wizard.hardware.microcode_package or 'none'})",
            f"GPU      : {', '.join(wizard.hardware.gpu_vendors) if wizard.hardware.gpu_vendors else 'none detected'}",
            f"Chassis  : {'Laptop' if wizard.hardware.is_laptop else 'Desktop'}",
            f"Drivers  : {', '.join(wizard.hardware.packages) if wizard.hardware.packages else 'base only'}",
        ]
        for idx, line in enumerate(lines):
            attr = curses.A_BOLD if idx == 0 else 0
            wizard._safe_addstr(y + idx, x, line[:w], attr)
        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        if key in (10, 13, curses.KEY_ENTER, curses.KEY_RIGHT):
            wizard.status_message = ""
            return 1
        if key in (ord("q"), ord("Q"), 27):
            return -1


def step_network(wizard: Any) -> int:
    cursor = 0
    while True:
        y, x, h, w = wizard._frame(
            "Network & Wi-Fi",
            "s: Scan Wi-Fi   Enter: Connect/Next   b: Back   n: Next",
        )
        net = wizard.network
        status_str = (
            f"Online ({net['type']}: {net['active_name']})"
            if net.get("online")
            else "Offline (press 's' to scan Wi-Fi or 'n' to continue)"
        )
        wizard._safe_addstr(y, x, f"Status: {status_str}"[:w], curses.A_BOLD)

        list_top = y + 2
        max_rows = max(1, h - 3)
        if not wizard.wifi_networks:
            wizard._safe_addstr(list_top, x, "No Wi-Fi scan results yet. Press 's' to scan.", curses.A_DIM)
        else:
            for idx, item in enumerate(wizard.wifi_networks[:max_rows]):
                active_tag = "*" if item["active"] else " "
                row = f"[{active_tag}] {item['ssid']:<28} {item['signal']:>3}%  {item['security']}"
                attr = curses.A_REVERSE if idx == cursor else 0
                wizard._safe_addstr(list_top + idx, x, row[:w].ljust(min(w, len(row))), attr)

        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        if key in (ord("s"), ord("S")):
            wizard.status_message = "Scanning Wi-Fi..."
            wizard._frame("Network & Wi-Fi", "Scanning...")
            wizard.stdscr.refresh()
            wizard.wifi_networks = scan_wifi().get("networks", [])
            wizard.network = probe_network()
            cursor = 0
            wizard.status_message = f"Found {len(wizard.wifi_networks)} network(s)."
        elif key in (curses.KEY_UP, ord("k")):
            if wizard.wifi_networks:
                cursor = max(0, cursor - 1)
        elif key in (curses.KEY_DOWN, ord("j")):
            if wizard.wifi_networks:
                cursor = min(len(wizard.wifi_networks) - 1, cursor + 1)
        elif key in (10, 13, curses.KEY_ENTER):
            if wizard.wifi_networks:
                chosen = wizard.wifi_networks[cursor]
                pw = ""
                if str(chosen.get("security", "")).lower() not in ("", "open", "--"):
                    entered = wizard._prompt_inline(f"Password for {chosen['ssid']}", "", secret=True)
                    if entered is None:
                        continue
                    pw = entered
                res = connect_wifi(chosen["ssid"], pw)
                wizard.network = probe_network()
                wizard.status_message = (
                    f"Connected to {chosen['ssid']}."
                    if res["ok"]
                    else f"Failed: {res['error']}"
                )
            else:
                wizard.status_message = ""
                return 1
        elif key in (ord("n"), ord("N"), curses.KEY_RIGHT):
            wizard.status_message = ""
            return 1
        elif key in (ord("b"), ord("B"), curses.KEY_LEFT):
            wizard.status_message = ""
            return -2
        elif key in (ord("q"), ord("Q"), 27):
            return -1


def step_disk(wizard: Any) -> int:
    cursor = 0
    while True:
        mode = wizard.state["mode"]
        if mode == "dual-boot":
            items = [
                ("Mode", "dual-boot (reuse existing ESP, format root Btrfs)"),
                ("EFI Partition", wizard.state["efi_partition"]),
                ("Root Partition", wizard.state["root_partition"]),
            ]
        else:
            items = [
                ("Mode", "full-disk (ERASE disk, 1G FAT32 ESP + Btrfs root)"),
                ("Target Disk", wizard.state["target_disk"]),
            ]
        cursor = min(cursor, len(items) - 1)
        y, x, h, w = wizard._frame(
            "Disk & Mode",
            "Up/Down: Select   Enter: Edit/Toggle   n: Next   b: Back",
        )

        for idx, (label, val) in enumerate(items):
            row = f"{label:<16}: {val}"
            attr = curses.A_REVERSE if idx == cursor else 0
            wizard._safe_addstr(y + idx, x, row[:w].ljust(w), attr)

        info_y = y + len(items) + 1
        wizard._safe_addstr(info_y, x, "Candidate disks:", curses.A_BOLD)
        row_idx = info_y + 1
        for disk in wizard.disks:
            if row_idx >= y + h:
                break
            line = f"  {disk['path']:<14} {disk['size']:<8} {disk['transport']:<6} {disk['model']}"
            wizard._safe_addstr(row_idx, x, line[:w], curses.A_DIM)
            row_idx += 1
            for part in disk.get("partitions", []):
                if row_idx >= y + h:
                    break
                pline = f"    {part['path']:<12} {part['size']:<8} {part['fstype'] or '-':<8} {part['label']}"
                wizard._safe_addstr(row_idx, x, pline[:w], curses.A_DIM)
                row_idx += 1

        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        if key in (curses.KEY_UP, ord("k")):
            cursor = max(0, cursor - 1)
        elif key in (curses.KEY_DOWN, ord("j")):
            cursor = min(len(items) - 1, cursor + 1)
        elif key in (10, 13, curses.KEY_ENTER, ord(" ")):
            if cursor == 0:
                wizard.state["mode"] = "full-disk" if mode == "dual-boot" else "dual-boot"
            elif mode == "dual-boot" and cursor == 1:
                val = wizard._prompt_inline("Existing EFI Partition", wizard.state["efi_partition"])
                if val:
                    wizard.state["efi_partition"] = val.strip()
            elif mode == "dual-boot" and cursor == 2:
                val = wizard._prompt_inline("Target Root Partition", wizard.state["root_partition"])
                if val:
                    wizard.state["root_partition"] = val.strip()
            elif mode == "full-disk" and cursor == 1:
                val = wizard._prompt_inline("Target Disk (ALL DATA ERASED)", wizard.state["target_disk"])
                if val:
                    wizard.state["target_disk"] = val.strip()
        elif key in (ord("n"), ord("N"), curses.KEY_RIGHT):
            if mode == "dual-boot" and wizard.state["efi_partition"] == wizard.state["root_partition"]:
                wizard.status_message = "EFI and root partitions must be distinct."
                continue
            wizard.status_message = ""
            return 1
        elif key in (ord("b"), ord("B"), curses.KEY_LEFT):
            wizard.status_message = ""
            return -2
        elif key in (ord("q"), ord("Q"), 27):
            return -1


def step_account(wizard: Any) -> int:
    fields = [
        ("Hostname", "hostname", False),
        ("Username", "username", False),
        ("Password", "password", True),
        ("Confirm Password", "password_confirm", True),
        ("Timezone", "timezone", False),
        ("Locale", "locale", False),
        ("Keymap", "keymap", False),
    ]
    cursor = 0
    while True:
        y, x, _, w = wizard._frame(
            "Account & Region",
            "Up/Down: Field   Enter: Edit   n: Next   b: Back",
        )
        for idx, (label, key_name, secret) in enumerate(fields):
            raw_val = str(wizard.state[key_name])
            shown = ("*" * len(raw_val)) if secret else raw_val
            if secret and not raw_val:
                shown = "(empty)"
            row = f"{label:<18}: {shown}"
            attr = curses.A_REVERSE if idx == cursor else 0
            wizard._safe_addstr(y + idx, x, row[:w].ljust(w), attr)
        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        if key in (curses.KEY_UP, ord("k")):
            cursor = max(0, cursor - 1)
        elif key in (curses.KEY_DOWN, ord("j")):
            cursor = min(len(fields) - 1, cursor + 1)
        elif key in (10, 13, curses.KEY_ENTER):
            label, key_name, secret = fields[cursor]
            val = wizard._prompt_inline(label, str(wizard.state[key_name]), secret=secret)
            if val is not None:
                wizard.state[key_name] = val if secret else val.strip()
        elif key in (ord("n"), ord("N"), curses.KEY_RIGHT):
            if not wizard.state["hostname"] or not wizard.state["username"]:
                wizard.status_message = "Hostname and username are required."
                continue
            if wizard.state["password"] != wizard.state["password_confirm"]:
                wizard.status_message = "Passwords do not match."
                continue
            wizard.status_message = ""
            return 1
        elif key in (ord("b"), ord("B"), curses.KEY_LEFT):
            wizard.status_message = ""
            return -2
        elif key in (ord("q"), ord("Q"), 27):
            return -1


def step_apps(wizard: Any) -> int:
    cursor = 0
    scroll = 0
    while True:
        y, x, h, w = wizard._frame(
            "Opt-in Applications (0 selected by default)",
            "Up/Down: Move   Space: Toggle   n: Next   b: Back",
        )
        max_rows = max(1, h - 1)
        if cursor < scroll:
            scroll = cursor
        elif cursor >= scroll + max_rows:
            scroll = cursor - max_rows + 1

        visible = wizard.catalog[scroll : scroll + max_rows]
        for offset, app in enumerate(visible):
            idx = scroll + offset
            avail = is_app_available(app)
            if not avail:
                box = "[-]"
                note = " [unavailable]"
            elif app["id"] in wizard.state["apps"]:
                box = "[x]"
                note = ""
            else:
                box = "[ ]"
                note = ""
            row = f"{box} {app['name']:<18} ({app['category']}, {app['method']}){note}"
            attr = curses.A_REVERSE if idx == cursor else (curses.A_DIM if not avail else 0)
            wizard._safe_addstr(y + offset, x, row[:w].ljust(w), attr)

        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        if key in (curses.KEY_UP, ord("k")):
            if wizard.catalog:
                cursor = max(0, cursor - 1)
        elif key in (curses.KEY_DOWN, ord("j")):
            if wizard.catalog:
                cursor = min(len(wizard.catalog) - 1, cursor + 1)
        elif key in (ord(" "), 10, 13, curses.KEY_ENTER):
            if wizard.catalog:
                app = wizard.catalog[cursor]
                if not is_app_available(app):
                    wizard.status_message = f"{app['name']} is unavailable."
                else:
                    wizard.status_message = ""
                    if app["id"] in wizard.state["apps"]:
                        wizard.state["apps"].remove(app["id"])
                    else:
                        wizard.state["apps"].add(app["id"])
        elif key in (ord("n"), ord("N"), curses.KEY_RIGHT):
            wizard.status_message = ""
            return 1
        elif key in (ord("b"), ord("B"), curses.KEY_LEFT):
            wizard.status_message = ""
            return -2
        elif key in (ord("q"), ord("Q"), 27):
            return -1


def step_review(wizard: Any) -> tuple[int, dict[str, Any] | None]:
    config = wizard._build_config()
    while True:
        y, x, _, w = wizard._frame(
            "Review & Confirm",
            "Enter: Begin Install   b: Back   q: Cancel",
        )
        disk_line = (
            f"ESP {config['efi_partition']} + Root {config['root_partition']}"
            if config["mode"] == "dual-boot"
            else f"ERASE {config['target_disk']}"
        )
        lines = [
            f"Mode       : {config['mode']}",
            f"Target     : {disk_line}",
            f"Firmware   : {'UEFI' if wizard.hardware.is_uefi else 'BIOS'}",
            f"Hostname   : {config['hostname']}",
            f"Username   : {config['username']} (shell: /usr/bin/fish)",
            f"Password   : {'set' if config['password'] else 'not set'}",
            f"Timezone   : {config['timezone']}",
            f"Locale     : {config['locale']}",
            f"Keymap     : {config['keymap']}",
            f"Opt-in apps: {', '.join(config['apps']) if config['apps'] else 'none'}",
        ]
        for idx, line in enumerate(lines):
            wizard._safe_addstr(y + idx, x, line[:w])
        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        if key in (10, 13, curses.KEY_ENTER):
            if wizard.install_runner is not None:
                wizard._run_live_progress(config)
            return 2, config
        if key in (ord("b"), ord("B"), curses.KEY_LEFT):
            return -2, None
        if key in (ord("q"), ord("Q"), 27):
            return -1, None
