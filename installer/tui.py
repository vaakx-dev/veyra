from __future__ import annotations

import getpass
import sys
from typing import Any, Callable

try:
    import curses
except ImportError:
    curses = None

from installer.disk import list_candidate_disks
from installer.hardware import HardwareProfile, detect_hardware
from installer.network import connect_wifi, probe_network, scan_wifi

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


class _CursesWizard:
    def __init__(
        self,
        stdscr: Any,
        catalog: list[dict[str, Any]],
        hardware: HardwareProfile,
        dry_run: bool,
        install_runner: InstallRunnerFn | None = None,
    ) -> None:
        self.stdscr = stdscr
        self.catalog = catalog
        self.hardware = hardware
        self.dry_run = dry_run
        self.install_runner = install_runner
        self.disks = list_candidate_disks()
        self.network = probe_network()
        self.wifi_networks: list[dict[str, Any]] = []
        self.status_message = ""
        self.step = 0
        self.total_steps = 6

        default_disk = self.disks[0]["path"] if self.disks else "/dev/nvme0n1"
        default_efi = "/dev/nvme0n1p1"
        default_root = "/dev/nvme0n1p5"
        if self.disks and self.disks[0].get("partitions"):
            parts = self.disks[0]["partitions"]
            vfat_parts = [p for p in parts if str(p.get("fstype", "")).lower() in ("vfat", "fat32")]
            if vfat_parts:
                default_efi = vfat_parts[0]["path"]
            elif parts:
                default_efi = parts[0]["path"]
            if len(parts) > 1:
                default_root = parts[-1]["path"]

        self.state: dict[str, Any] = {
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

    def _safe_addstr(self, y: int, x: int, text: str, attr: int = 0) -> None:
        max_y, max_x = self.stdscr.getmaxyx()
        if y < 0 or y >= max_y or x >= max_x:
            return
        avail = max(0, max_x - x - 1)
        if avail <= 0:
            return
        try:
            self.stdscr.addnstr(y, x, text, avail, attr)
        except Exception:
            pass

    def _frame(self, title: str, footer: str) -> tuple[int, int, int, int]:
        self.stdscr.erase()
        max_y, max_x = self.stdscr.getmaxyx()
        box_w = min(78, max(44, max_x - 4))
        box_h = min(24, max(16, max_y - 2))
        top = max(0, (max_y - box_h) // 2)
        left = max(0, (max_x - box_w) // 2)

        win = self.stdscr.derwin(box_h, box_w, top, left)
        win.box()

        header = f" VEYRA LINUX  [{self.step + 1}/{self.total_steps}] {title} "
        self._safe_addstr(top, left + 2, header[: box_w - 4], curses.A_BOLD)
        if self.dry_run:
            badge = " DRY-RUN "
            self._safe_addstr(top, left + box_w - len(badge) - 2, badge, curses.A_REVERSE)

        self._safe_addstr(top + box_h - 2, left + 2, " " * (box_w - 4))
        self._safe_addstr(top + box_h - 2, left + 2, footer[: box_w - 4], curses.A_DIM)
        if self.status_message:
            self._safe_addstr(top + box_h - 3, left + 2, self.status_message[: box_w - 4], curses.A_BOLD)

        return top + 2, left + 3, box_h - 5, box_w - 6

    def _prompt_inline(self, prompt_label: str, initial: str = "", secret: bool = False) -> str | None:
        buf = list(initial)
        curses.curs_set(1)
        try:
            while True:
                max_y, max_x = self.stdscr.getmaxyx()
                box_w = min(64, max(36, max_x - 6))
                top = max(0, max_y // 2 - 2)
                left = max(0, (max_x - box_w) // 2)
                popup = self.stdscr.derwin(5, box_w, top, left)
                popup.erase()
                popup.box()
                self._safe_addstr(top + 1, left + 2, prompt_label[: box_w - 4], curses.A_BOLD)
                shown = "*" * len(buf) if secret else "".join(buf)
                field_w = box_w - 6
                visible = shown[-field_w:] if len(shown) > field_w else shown
                self._safe_addstr(top + 2, left + 2, f"> {visible}".ljust(box_w - 4), curses.A_REVERSE)
                self._safe_addstr(top + 3, left + 2, "Enter: save   Esc: cancel", curses.A_DIM)
                self.stdscr.refresh()
                key = self.stdscr.getch()
                if key in (10, 13, curses.KEY_ENTER):
                    return "".join(buf)
                if key == 27:
                    return None
                if key in (curses.KEY_BACKSPACE, 127, 8):
                    if buf:
                        buf.pop()
                elif 32 <= key <= 126:
                    buf.append(chr(key))
        finally:
            curses.curs_set(0)

    def _step_welcome(self) -> int:
        while True:
            y, x, _, w = self._frame("Welcome & Hardware", "Enter: Next   q: Quit")
            lines = [
                "Minimal monochrome Arch-based workstation with Niri + Quickshell.",
                "Btrfs subvolumes, Snapper snapshots, and Limine bootloader.",
                "",
                f"Firmware : {'UEFI' if self.hardware.is_uefi else 'BIOS'}",
                f"CPU      : {self.hardware.cpu_vendor} ({self.hardware.microcode_package or 'none'})",
                f"GPU      : {', '.join(self.hardware.gpu_vendors) if self.hardware.gpu_vendors else 'none detected'}",
                f"Chassis  : {'Laptop' if self.hardware.is_laptop else 'Desktop'}",
                f"Drivers  : {', '.join(self.hardware.packages) if self.hardware.packages else 'base only'}",
            ]
            for idx, line in enumerate(lines):
                attr = curses.A_BOLD if idx == 0 else 0
                self._safe_addstr(y + idx, x, line[:w], attr)
            self.stdscr.refresh()
            key = self.stdscr.getch()
            if key in (10, 13, curses.KEY_ENTER, curses.KEY_RIGHT):
                self.status_message = ""
                return 1
            if key in (ord("q"), ord("Q"), 27):
                return -1

    def _step_network(self) -> int:
        cursor = 0
        while True:
            y, x, h, w = self._frame(
                "Network & Wi-Fi",
                "s: Scan Wi-Fi   Enter: Connect/Next   b: Back   n: Next",
            )
            net = self.network
            status_str = (
                f"Online ({net['type']}: {net['active_name']})"
                if net.get("online")
                else "Offline (press 's' to scan Wi-Fi or 'n' to continue)"
            )
            self._safe_addstr(y, x, f"Status: {status_str}"[:w], curses.A_BOLD)

            list_top = y + 2
            max_rows = max(1, h - 3)
            if not self.wifi_networks:
                self._safe_addstr(list_top, x, "No Wi-Fi scan results yet. Press 's' to scan.", curses.A_DIM)
            else:
                for idx, item in enumerate(self.wifi_networks[:max_rows]):
                    active_tag = "*" if item["active"] else " "
                    row = f"[{active_tag}] {item['ssid']:<28} {item['signal']:>3}%  {item['security']}"
                    attr = curses.A_REVERSE if idx == cursor else 0
                    self._safe_addstr(list_top + idx, x, row[:w].ljust(min(w, len(row))), attr)

            self.stdscr.refresh()
            key = self.stdscr.getch()
            if key in (ord("s"), ord("S")):
                self.status_message = "Scanning Wi-Fi..."
                self._frame("Network & Wi-Fi", "Scanning...")
                self.stdscr.refresh()
                self.wifi_networks = scan_wifi().get("networks", [])
                self.network = probe_network()
                cursor = 0
                self.status_message = f"Found {len(self.wifi_networks)} network(s)."
            elif key in (curses.KEY_UP, ord("k")):
                if self.wifi_networks:
                    cursor = max(0, cursor - 1)
            elif key in (curses.KEY_DOWN, ord("j")):
                if self.wifi_networks:
                    cursor = min(len(self.wifi_networks) - 1, cursor + 1)
            elif key in (10, 13, curses.KEY_ENTER):
                if self.wifi_networks:
                    chosen = self.wifi_networks[cursor]
                    pw = ""
                    if str(chosen.get("security", "")).lower() not in ("", "open", "--"):
                        entered = self._prompt_inline(f"Password for {chosen['ssid']}", "", secret=True)
                        if entered is None:
                            continue
                        pw = entered
                    res = connect_wifi(chosen["ssid"], pw)
                    self.network = probe_network()
                    self.status_message = (
                        f"Connected to {chosen['ssid']}."
                        if res["ok"]
                        else f"Failed: {res['error']}"
                    )
                else:
                    self.status_message = ""
                    return 1
            elif key in (ord("n"), ord("N"), curses.KEY_RIGHT):
                self.status_message = ""
                return 1
            elif key in (ord("b"), ord("B"), curses.KEY_LEFT):
                self.status_message = ""
                return -2
            elif key in (ord("q"), ord("Q"), 27):
                return -1

    def _step_disk(self) -> int:
        cursor = 0
        while True:
            mode = self.state["mode"]
            if mode == "dual-boot":
                items = [
                    ("Mode", "dual-boot (reuse existing ESP, format root Btrfs)"),
                    ("EFI Partition", self.state["efi_partition"]),
                    ("Root Partition", self.state["root_partition"]),
                ]
            else:
                items = [
                    ("Mode", "full-disk (ERASE disk, 1G FAT32 ESP + Btrfs root)"),
                    ("Target Disk", self.state["target_disk"]),
                ]
            cursor = min(cursor, len(items) - 1)
            y, x, h, w = self._frame(
                "Disk & Mode",
                "Up/Down: Select   Enter: Edit/Toggle   n: Next   b: Back",
            )

            for idx, (label, val) in enumerate(items):
                row = f"{label:<16}: {val}"
                attr = curses.A_REVERSE if idx == cursor else 0
                self._safe_addstr(y + idx, x, row[:w].ljust(w), attr)

            info_y = y + len(items) + 1
            self._safe_addstr(info_y, x, "Candidate disks:", curses.A_BOLD)
            row_idx = info_y + 1
            for disk in self.disks:
                if row_idx >= y + h:
                    break
                line = f"  {disk['path']:<14} {disk['size']:<8} {disk['transport']:<6} {disk['model']}"
                self._safe_addstr(row_idx, x, line[:w], curses.A_DIM)
                row_idx += 1
                for part in disk.get("partitions", []):
                    if row_idx >= y + h:
                        break
                    pline = f"    {part['path']:<12} {part['size']:<8} {part['fstype'] or '-':<8} {part['label']}"
                    self._safe_addstr(row_idx, x, pline[:w], curses.A_DIM)
                    row_idx += 1

            self.stdscr.refresh()
            key = self.stdscr.getch()
            if key in (curses.KEY_UP, ord("k")):
                cursor = max(0, cursor - 1)
            elif key in (curses.KEY_DOWN, ord("j")):
                cursor = min(len(items) - 1, cursor + 1)
            elif key in (10, 13, curses.KEY_ENTER, ord(" ")):
                if cursor == 0:
                    self.state["mode"] = "full-disk" if mode == "dual-boot" else "dual-boot"
                elif mode == "dual-boot" and cursor == 1:
                    val = self._prompt_inline("Existing EFI Partition", self.state["efi_partition"])
                    if val:
                        self.state["efi_partition"] = val.strip()
                elif mode == "dual-boot" and cursor == 2:
                    val = self._prompt_inline("Target Root Partition", self.state["root_partition"])
                    if val:
                        self.state["root_partition"] = val.strip()
                elif mode == "full-disk" and cursor == 1:
                    val = self._prompt_inline("Target Disk (ALL DATA ERASED)", self.state["target_disk"])
                    if val:
                        self.state["target_disk"] = val.strip()
            elif key in (ord("n"), ord("N"), curses.KEY_RIGHT):
                if mode == "dual-boot" and self.state["efi_partition"] == self.state["root_partition"]:
                    self.status_message = "EFI and root partitions must be distinct."
                    continue
                self.status_message = ""
                return 1
            elif key in (ord("b"), ord("B"), curses.KEY_LEFT):
                self.status_message = ""
                return -2
            elif key in (ord("q"), ord("Q"), 27):
                return -1

    def _step_account(self) -> int:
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
            y, x, _, w = self._frame(
                "Account & Region",
                "Up/Down: Field   Enter: Edit   n: Next   b: Back",
            )
            for idx, (label, key_name, secret) in enumerate(fields):
                raw_val = str(self.state[key_name])
                shown = ("*" * len(raw_val)) if secret else raw_val
                if secret and not raw_val:
                    shown = "(empty)"
                row = f"{label:<18}: {shown}"
                attr = curses.A_REVERSE if idx == cursor else 0
                self._safe_addstr(y + idx, x, row[:w].ljust(w), attr)
            self.stdscr.refresh()
            key = self.stdscr.getch()
            if key in (curses.KEY_UP, ord("k")):
                cursor = max(0, cursor - 1)
            elif key in (curses.KEY_DOWN, ord("j")):
                cursor = min(len(fields) - 1, cursor + 1)
            elif key in (10, 13, curses.KEY_ENTER):
                label, key_name, secret = fields[cursor]
                val = self._prompt_inline(label, str(self.state[key_name]), secret=secret)
                if val is not None:
                    self.state[key_name] = val if secret else val.strip()
            elif key in (ord("n"), ord("N"), curses.KEY_RIGHT):
                if not self.state["hostname"] or not self.state["username"]:
                    self.status_message = "Hostname and username are required."
                    continue
                if self.state["password"] != self.state["password_confirm"]:
                    self.status_message = "Passwords do not match."
                    continue
                self.status_message = ""
                return 1
            elif key in (ord("b"), ord("B"), curses.KEY_LEFT):
                self.status_message = ""
                return -2
            elif key in (ord("q"), ord("Q"), 27):
                return -1

    def _step_apps(self) -> int:
        cursor = 0
        scroll = 0
        while True:
            y, x, h, w = self._frame(
                "Opt-in Applications (0 selected by default)",
                "Up/Down: Move   Space: Toggle   n: Next   b: Back",
            )
            max_rows = max(1, h - 1)
            if cursor < scroll:
                scroll = cursor
            elif cursor >= scroll + max_rows:
                scroll = cursor - max_rows + 1

            visible = self.catalog[scroll : scroll + max_rows]
            for offset, app in enumerate(visible):
                idx = scroll + offset
                avail = is_app_available(app)
                if not avail:
                    box = "[-]"
                    note = " [unavailable]"
                elif app["id"] in self.state["apps"]:
                    box = "[x]"
                    note = ""
                else:
                    box = "[ ]"
                    note = ""
                row = f"{box} {app['name']:<18} ({app['category']}, {app['method']}){note}"
                attr = curses.A_REVERSE if idx == cursor else (curses.A_DIM if not avail else 0)
                self._safe_addstr(y + offset, x, row[:w].ljust(w), attr)

            self.stdscr.refresh()
            key = self.stdscr.getch()
            if key in (curses.KEY_UP, ord("k")):
                if self.catalog:
                    cursor = max(0, cursor - 1)
            elif key in (curses.KEY_DOWN, ord("j")):
                if self.catalog:
                    cursor = min(len(self.catalog) - 1, cursor + 1)
            elif key in (ord(" "), 10, 13, curses.KEY_ENTER):
                if self.catalog:
                    app = self.catalog[cursor]
                    if not is_app_available(app):
                        self.status_message = f"{app['name']} is unavailable."
                    else:
                        self.status_message = ""
                        if app["id"] in self.state["apps"]:
                            self.state["apps"].remove(app["id"])
                        else:
                            self.state["apps"].add(app["id"])
            elif key in (ord("n"), ord("N"), curses.KEY_RIGHT):
                self.status_message = ""
                return 1
            elif key in (ord("b"), ord("B"), curses.KEY_LEFT):
                self.status_message = ""
                return -2
            elif key in (ord("q"), ord("Q"), 27):
                return -1

    def _build_config(self) -> dict[str, Any]:
        selected_apps = [app["id"] for app in self.catalog if app["id"] in self.state["apps"]]
        mode = self.state["mode"]
        return {
            "mode": mode,
            "target_disk": self.state["target_disk"] if mode == "full-disk" else "",
            "efi_partition": self.state["efi_partition"] if mode == "dual-boot" else "",
            "root_partition": self.state["root_partition"] if mode == "dual-boot" else "",
            "hostname": self.state["hostname"],
            "username": self.state["username"],
            "password": self.state["password"],
            "timezone": self.state["timezone"],
            "locale": self.state["locale"],
            "keymap": self.state["keymap"],
            "apps": selected_apps,
        }

    def _run_live_progress(self, config: dict[str, Any]) -> None:
        if self.install_runner is None:
            return
        logs: list[str] = []
        current_label = "Starting installation..."
        current_idx = 0
        total = 8
        finished = False
        error_msg = ""

        def draw() -> None:
            y, x, h, w = self._frame(
                "Installing Veyra Linux",
                "Press any key to exit" if finished else "Please wait...",
            )
            bar_w = max(10, w - 12)
            filled = int(bar_w * (current_idx / max(1, total)))
            bar = "[" + "#" * filled + "-" * (bar_w - filled) + f"] {current_idx}/{total}"
            self._safe_addstr(y, x, bar[:w], curses.A_BOLD)
            self._safe_addstr(y + 1, x, current_label[:w])
            if error_msg:
                self._safe_addstr(y + 2, x, f"ERROR: {error_msg}"[:w], curses.A_REVERSE)
            log_top = y + 3
            log_rows = max(1, h - 4)
            for idx, line in enumerate(logs[-log_rows:]):
                self._safe_addstr(log_top + idx, x, line[:w], curses.A_DIM)
            self.stdscr.refresh()

        def on_event(event: dict[str, Any]) -> None:
            nonlocal current_label, current_idx, total, error_msg
            etype = event.get("type")
            if etype == "step":
                current_idx = int(event.get("index", current_idx))
                total = int(event.get("total", total))
                current_label = f"{event.get('label', '')} ({event.get('status', '')})"
                logs.append(f"[{current_idx}/{total}] {current_label}")
            elif etype == "log":
                logs.append(str(event.get("line", "")))
            elif etype == "warn":
                logs.append(f"WARN: {event.get('message', '')}")
            elif etype == "done":
                current_idx = total
                current_label = str(event.get("message", "Installation complete"))
                logs.append(current_label)
            elif etype == "error":
                error_msg = str(event.get("message", "Installation failed"))
                logs.append(f"ERROR: {error_msg}")
            draw()

        draw()
        try:
            self.install_runner(config, on_event)
        except Exception as exc:
            error_msg = str(exc)
            logs.append(f"ERROR: {error_msg}")
        finished = True
        draw()
        self.stdscr.getch()

    def _step_review(self) -> tuple[int, dict[str, Any] | None]:
        config = self._build_config()
        while True:
            y, x, _, w = self._frame(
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
                f"Firmware   : {'UEFI' if self.hardware.is_uefi else 'BIOS'}",
                f"Hostname   : {config['hostname']}",
                f"Username   : {config['username']} (shell: /usr/bin/fish)",
                f"Password   : {'set' if config['password'] else 'not set'}",
                f"Timezone   : {config['timezone']}",
                f"Locale     : {config['locale']}",
                f"Keymap     : {config['keymap']}",
                f"Opt-in apps: {', '.join(config['apps']) if config['apps'] else 'none'}",
            ]
            for idx, line in enumerate(lines):
                self._safe_addstr(y + idx, x, line[:w])
            self.stdscr.refresh()
            key = self.stdscr.getch()
            if key in (10, 13, curses.KEY_ENTER):
                if self.install_runner is not None:
                    self._run_live_progress(config)
                return 2, config
            if key in (ord("b"), ord("B"), curses.KEY_LEFT):
                return -2, None
            if key in (ord("q"), ord("Q"), 27):
                return -1, None

    def run(self) -> dict[str, Any] | None:
        curses.curs_set(0)
        self.stdscr.keypad(True)
        steps = [
            self._step_welcome,
            self._step_network,
            self._step_disk,
            self._step_account,
            self._step_apps,
        ]
        while True:
            if self.step < len(steps):
                action = steps[self.step]()
                if action == -1:
                    return None
                if action == -2:
                    self.step = max(0, self.step - 1)
                else:
                    self.step += 1
            else:
                action, config = self._step_review()
                if action == -1:
                    return None
                if action == -2:
                    self.step = len(steps) - 1
                else:
                    return config


def run_curses_wizard(
    catalog: list[dict[str, Any]],
    hardware: HardwareProfile | None = None,
    dry_run: bool = False,
    install_runner: InstallRunnerFn | None = None,
) -> dict[str, Any] | None:
    if curses is None:
        raise RuntimeError("curses is unavailable")
    detected = hardware or detect_hardware()

    def _entry(stdscr: Any) -> dict[str, Any] | None:
        wizard = _CursesWizard(
            stdscr=stdscr,
            catalog=catalog,
            hardware=detected,
            dry_run=dry_run,
            install_runner=install_runner,
        )
        return wizard.run()

    return curses.wrapper(_entry)


def run_tui_wizard(
    catalog: list[dict[str, Any]],
    hardware: HardwareProfile | None = None,
    dry_run: bool = False,
    input_fn: InputFn = input,
    output_fn: OutputFn = print,
    install_runner: InstallRunnerFn | None = None,
) -> dict[str, Any] | None:
    use_curses = (
        curses is not None
        and input_fn is input
        and output_fn is print
        and sys.stdin.isatty()
        and sys.stdout.isatty()
    )
    if use_curses:
        try:
            return run_curses_wizard(
                catalog=catalog,
                hardware=hardware,
                dry_run=dry_run,
                install_runner=install_runner,
            )
        except Exception:
            pass
    return run_plain_wizard(
        catalog=catalog,
        hardware=hardware,
        dry_run=dry_run,
        input_fn=input_fn,
        output_fn=output_fn,
    )
