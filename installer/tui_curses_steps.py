from __future__ import annotations

from typing import Any

try:
    import curses
except ImportError:
    curses = None

from installer.network import connect_wifi, probe_network, scan_wifi
from installer.tui_common import (
    format_app_row,
    format_disk_lines,
    format_hardware_lines,
    format_review_lines,
    is_app_available,
)

ACCOUNT_FIELDS: tuple[tuple[str, str, bool], ...] = (
    ("Hostname", "hostname", False),
    ("Username", "username", False),
    ("Password", "password", True),
    ("Confirm Password", "password_confirm", True),
    ("Timezone", "timezone", False),
    ("Locale", "locale", False),
    ("Keymap", "keymap", False),
)


def _is_enter(key: int) -> bool:
    return key in (10, 13, curses.KEY_ENTER)


def _move_cursor(cursor: int, key: int, count: int) -> int:
    if count <= 0:
        return 0
    if key in (curses.KEY_UP, ord("k")):
        return max(0, cursor - 1)
    if key in (curses.KEY_DOWN, ord("j")):
        return min(count - 1, cursor + 1)
    return cursor


def _nav_action(wizard: Any, key: int, *, allow_back: bool = True, allow_next: bool = True) -> int:
    if allow_next and key in (ord("n"), ord("N"), curses.KEY_RIGHT):
        wizard.status_message = ""
        return 1
    if allow_back and key in (ord("b"), ord("B"), curses.KEY_LEFT):
        wizard.status_message = ""
        return -2
    if key in (ord("q"), ord("Q"), 27):
        return -1
    return 0


def step_welcome(wizard: Any) -> int:
    lines = [
        "Minimal monochrome Arch-based workstation with Niri + Quickshell.",
        "Btrfs subvolumes, Snapper snapshots, and Limine bootloader.",
        "",
        *format_hardware_lines(wizard.hardware),
    ]
    while True:
        y, x, _, w = wizard._frame("Welcome & Hardware", "Enter: Next   q: Quit")
        for idx, line in enumerate(lines):
            wizard._safe_addstr(y + idx, x, line[:w], curses.A_BOLD if idx == 0 else 0)
        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        if _is_enter(key) or key == curses.KEY_RIGHT:
            wizard.status_message = ""
            return 1
        if key in (ord("q"), ord("Q"), 27):
            return -1


def _connect_selected_wifi(wizard: Any, chosen: dict[str, Any]) -> None:
    pw = ""
    if str(chosen.get("security", "")).lower() not in ("", "open", "--"):
        entered = wizard._prompt_inline(f"Password for {chosen['ssid']}", "", secret=True)
        if entered is None:
            return
        pw = entered
    res = connect_wifi(chosen["ssid"], pw)
    wizard.network = probe_network()
    wizard.status_message = f"Connected to {chosen['ssid']}." if res["ok"] else f"Failed: {res['error']}"


def step_network(wizard: Any) -> int:
    cursor = 0
    while True:
        y, x, h, w = wizard._frame("Network & Wi-Fi", "s: Scan Wi-Fi   Enter: Connect/Next   b: Back   n: Next")
        net = wizard.network
        status = (
            f"Online ({net['type']}: {net['active_name']})"
            if net.get("online")
            else "Offline (press 's' to scan Wi-Fi or 'n' to continue)"
        )
        wizard._safe_addstr(y, x, f"Status: {status}"[:w], curses.A_BOLD)
        if not wizard.wifi_networks:
            wizard._safe_addstr(y + 2, x, "No Wi-Fi scan results yet. Press 's' to scan.", curses.A_DIM)
        else:
            for idx, item in enumerate(wizard.wifi_networks[: max(1, h - 3)]):
                row = f"[{'*' if item['active'] else ' '}] {item['ssid']:<28} {item['signal']:>3}%  {item['security']}"
                wizard._safe_addstr(y + 2 + idx, x, row[:w].ljust(min(w, len(row))), curses.A_REVERSE if idx == cursor else 0)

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
            continue
        cursor = _move_cursor(cursor, key, len(wizard.wifi_networks))
        if _is_enter(key):
            if not wizard.wifi_networks:
                wizard.status_message = ""
                return 1
            _connect_selected_wifi(wizard, wizard.wifi_networks[cursor])
            continue
        if nav := _nav_action(wizard, key):
            return nav


def _edit_disk_field(wizard: Any, mode: str, cursor: int) -> None:
    if cursor == 0:
        wizard.state["mode"] = "full-disk" if mode == "dual-boot" else "dual-boot"
        return
    prompts = (
        {1: ("Existing EFI Partition", "efi_partition"), 2: ("Target Root Partition", "root_partition")}
        if mode == "dual-boot"
        else {1: ("Target Disk (ALL DATA ERASED)", "target_disk")}
    )
    if target := prompts.get(cursor):
        val = wizard._prompt_inline(target[0], wizard.state[target[1]])
        if val:
            wizard.state[target[1]] = val.strip()


def step_disk(wizard: Any) -> int:
    cursor = 0
    while True:
        mode = wizard.state["mode"]
        items = (
            [
                ("Mode", "dual-boot (reuse existing ESP, format root Btrfs)"),
                ("EFI Partition", wizard.state["efi_partition"]),
                ("Root Partition", wizard.state["root_partition"]),
            ]
            if mode == "dual-boot"
            else [
                ("Mode", "full-disk (ERASE disk, 1G FAT32 ESP + Btrfs root)"),
                ("Target Disk", wizard.state["target_disk"]),
            ]
        )
        cursor = min(cursor, len(items) - 1)
        y, x, h, w = wizard._frame("Disk & Mode", "Up/Down: Select   Enter: Edit/Toggle   n: Next   b: Back")
        for idx, (label, val) in enumerate(items):
            wizard._safe_addstr(y + idx, x, f"{label:<16}: {val}"[:w].ljust(w), curses.A_REVERSE if idx == cursor else 0)

        info_y = y + len(items) + 1
        wizard._safe_addstr(info_y, x, "Candidate disks:", curses.A_BOLD)
        for offset, line in enumerate(format_disk_lines(wizard.disks, include_transport=True)):
            if info_y + 1 + offset >= y + h:
                break
            wizard._safe_addstr(info_y + 1 + offset, x, line[:w], curses.A_DIM)

        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        cursor = _move_cursor(cursor, key, len(items))
        if _is_enter(key) or key == ord(" "):
            _edit_disk_field(wizard, mode, cursor)
            continue
        if nav := _nav_action(wizard, key):
            if nav == 1 and mode == "dual-boot" and wizard.state["efi_partition"] == wizard.state["root_partition"]:
                wizard.status_message = "EFI and root partitions must be distinct."
                continue
            return nav


def step_account(wizard: Any) -> int:
    cursor = 0
    while True:
        y, x, _, w = wizard._frame("Account & Region", "Up/Down: Field   Enter: Edit   n: Next   b: Back")
        for idx, (label, key_name, secret) in enumerate(ACCOUNT_FIELDS):
            raw_val = str(wizard.state[key_name])
            shown = ("*" * len(raw_val) if raw_val else "(empty)") if secret else raw_val
            wizard._safe_addstr(y + idx, x, f"{label:<18}: {shown}"[:w].ljust(w), curses.A_REVERSE if idx == cursor else 0)

        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        cursor = _move_cursor(cursor, key, len(ACCOUNT_FIELDS))
        if _is_enter(key):
            label, key_name, secret = ACCOUNT_FIELDS[cursor]
            val = wizard._prompt_inline(label, str(wizard.state[key_name]), secret=secret)
            if val is not None:
                wizard.state[key_name] = val if secret else val.strip()
            continue
        if nav := _nav_action(wizard, key):
            if nav == 1 and (not wizard.state["hostname"] or not wizard.state["username"]):
                wizard.status_message = "Hostname and username are required."
                continue
            if nav == 1 and wizard.state["password"] != wizard.state["password_confirm"]:
                wizard.status_message = "Passwords do not match."
                continue
            return nav


def step_apps(wizard: Any) -> int:
    cursor, scroll = 0, 0
    while True:
        y, x, h, w = wizard._frame(
            "Opt-in Applications (0 selected by default)",
            "Up/Down: Move   Space: Toggle   n: Next   b: Back",
        )
        max_rows = max(1, h - 1)
        scroll = min(scroll, cursor) if cursor < scroll else max(scroll, cursor - max_rows + 1)
        for offset, app in enumerate(wizard.catalog[scroll : scroll + max_rows]):
            idx = scroll + offset
            avail = is_app_available(app)
            row = format_app_row(
                app, wizard.state["apps"],
                unavailable_box="[-]", selected_box="[x]", unselected_box="[ ]", name_width=18,
            )
            attr = curses.A_REVERSE if idx == cursor else (curses.A_DIM if not avail else 0)
            wizard._safe_addstr(y + offset, x, row[:w].ljust(w), attr)

        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        cursor = _move_cursor(cursor, key, len(wizard.catalog))
        if (key == ord(" ") or _is_enter(key)) and wizard.catalog:
            app = wizard.catalog[cursor]
            if not is_app_available(app):
                wizard.status_message = f"{app['name']} is unavailable."
            else:
                wizard.status_message = ""
                wizard.state["apps"].symmetric_difference_update({app["id"]})
            continue
        if nav := _nav_action(wizard, key):
            return nav


def step_review(wizard: Any) -> tuple[int, dict[str, Any] | None]:
    config = wizard._build_config()
    lines = format_review_lines(config, hardware=wizard.hardware, include_password=True)
    while True:
        y, x, _, w = wizard._frame("Review & Confirm", "Enter: Begin Install   b: Back   q: Cancel")
        for idx, line in enumerate(lines):
            wizard._safe_addstr(y + idx, x, line[:w])
        wizard.stdscr.refresh()
        key = wizard.stdscr.getch()
        if _is_enter(key):
            if wizard.install_runner is not None:
                wizard._run_live_progress(config)
            return 2, config
        if nav := _nav_action(wizard, key, allow_next=False):
            return nav, None
