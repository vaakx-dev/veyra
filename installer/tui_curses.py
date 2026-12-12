from __future__ import annotations

from typing import Any

try:
    import curses
except ImportError:
    curses = None

from installer.disk_probe import list_candidate_disks
from installer.hardware import HardwareProfile, detect_hardware
from installer.network import probe_network
from installer.tui_curses_steps import (
    step_account,
    step_apps,
    step_disk,
    step_network,
    step_review,
    step_welcome,
)
from installer.tui_plain import InstallRunnerFn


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

    def run(self) -> dict[str, Any] | None:
        curses.curs_set(0)
        self.stdscr.keypad(True)
        steps = [
            step_welcome,
            step_network,
            step_disk,
            step_account,
            step_apps,
        ]
        while True:
            if self.step < len(steps):
                action = steps[self.step](self)
                if action == -1:
                    return None
                if action == -2:
                    self.step = max(0, self.step - 1)
                else:
                    self.step += 1
            else:
                action, config = step_review(self)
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
