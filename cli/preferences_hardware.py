from __future__ import annotations

import math
import os
import re
import shutil
import struct
import subprocess
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from cli.paths import REPO_ROOT
from cli.preferences_network import profiles
from cli.preferences_system import SCHEMAS, read_schema
from cli.process import read, run

PROFILE_BUS = "org.freedesktop.UPower.PowerProfiles"
PROFILE_PATH = "/org/freedesktop/UPower/PowerProfiles"

CAPABILITY_COMMANDS = (
    "nmcli",
    "swayidle",
    "cliphist",
    "checkupdates",
    "trash-empty",
    "pw-play",
    "wpctl",
    "localectl",
    "hostnamectl",
    "timedatectl",
    "wlsunset",
    "brightnessctl",
)


def play_feedback() -> None:
    tone = b"".join(
        struct.pack("<h", int(2500 * math.sin(i * math.pi / 18) * math.sin(i * math.pi / 1800) ** 2))
        for i in range(1800)
    )
    subprocess.run(
        ["pw-play", "--raw", "--rate=24000", "--channels=1", "--format=s16", "-"],
        input=tone,
        check=True,
        timeout=4,
    )


def inputs() -> dict[str, bool]:
    paths = list(Path("/sys/class/input").glob("event*"))
    flags: set[str] = set()
    if paths:
        with ThreadPoolExecutor(max_workers=min(8, len(paths))) as pool:
            for output in pool.map(
                lambda path: read("udevadm", "info", "-q", "property", "-p", str(path)),
                paths,
            ):
                flags.update(output.splitlines())
    return {name: f"ID_INPUT_{name.upper()}=1" in flags for name in ("keyboard", "mouse", "touchpad")}


def thresholds(root: Path = Path("/sys/class/power_supply")) -> dict[str, dict[str, int]]:
    found: dict[str, dict[str, int]] = {}
    for battery in root.glob("BAT*"):
        if not re.fullmatch(r"BAT[0-9]+", battery.name):
            continue
        try:
            end = int((battery / "charge_control_end_threshold").read_text())
            start_file = battery / "charge_control_start_threshold"
            start = int(start_file.read_text()) if start_file.exists() else 0
            if 0 <= start < end <= 100:
                found[battery.name] = {"limit": end, "minimum": start + 1}
        except (OSError, ValueError):
            continue
    return found


def charge_limit(
    battery: str,
    value: str,
    *,
    get_thresholds: Callable[[], dict[str, dict[str, int]]] = thresholds,
    run_cmd: Callable[..., str] = run,
) -> None:
    info = get_thresholds().get(battery)
    if not info or value not in ("80", "90", "100") or int(value) < info["minimum"]:
        raise ValueError("Unsupported charge threshold")
    path = Path("/sys/class/power_supply") / battery / "charge_control_end_threshold"
    run_cmd(str(REPO_ROOT / "cli/veyra"), "request", "/usr/bin/tee", str(path), timeout=120, data=value + "\n")
    if int(path.read_text()) != int(value):
        raise ValueError("The battery did not accept that limit")


def capabilities(
    *,
    get_thresholds: Callable[[], dict[str, dict[str, int]]] = thresholds,
    list_profiles: Callable[[], list[dict[str, str]]] = profiles,
    get_schema: Callable[[tuple[str, str]], str | None] = read_schema,
) -> dict:
    search_path = os.getenv("PATH", "") + ":" + str(Path.home() / ".local/bin")
    has_cmd = {cmd: bool(shutil.which(cmd, path=search_path)) for cmd in CAPABILITY_COMMANDS}
    has_gsettings = bool(shutil.which("gsettings"))
    has_snapper = bool(shutil.which("snapper"))
    schema_targets = dict(SCHEMAS)
    if "GNOME" in os.getenv("XDG_CURRENT_DESKTOP", ""):
        for key in ("stickykeys-enable", "slowkeys-enable"):
            schema_targets[key] = ("org.gnome.desktop.a11y.keyboard", key)

    with ThreadPoolExecutor(max_workers=8) as pool:
        input_future = pool.submit(inputs)
        suspend_future = pool.submit(
            read,
            "busctl",
            "call",
            "org.freedesktop.login1",
            "/org/freedesktop/login1",
            "org.freedesktop.login1.Manager",
            "CanSuspend",
        )
        profiles_future = pool.submit(
            read, "busctl", "get-property", PROFILE_BUS, PROFILE_PATH, PROFILE_BUS, "ActiveProfile"
        )
        hostname_future = pool.submit(read, "hostnamectl", "--static")
        timezone_future = pool.submit(read, "timedatectl", "show", "-p", "Timezone", "--value")
        ntp_future = pool.submit(read, "timedatectl", "show", "-p", "NTP", "--value")
        locales_future = pool.submit(read, "locale", "-a")
        snapshot_futures = (
            {c: pool.submit(read, "snapper", "-c", c, "list", "--columns", "number") for c in ("root", "home")}
            if has_snapper
            else {}
        )
        connections_future = pool.submit(list_profiles) if has_cmd["nmcli"] else None
        schema_futures = (
            {key: pool.submit(get_schema, schema) for key, schema in schema_targets.items()}
            if has_gsettings
            else {}
        )

        caps = input_future.result()
        caps["camera"] = any(Path("/sys/class/video4linux").glob("video*"))
        caps["gio"] = bool(shutil.which("gio"))
        caps["region"] = os.getenv("LC_TIME") or os.getenv("LANG", "")
        caps["language"] = os.getenv("LANG", "")
        caps.update(has_cmd)
        caps["thresholds"] = get_thresholds() if shutil.which("pkexec") else {}
        caps["lid"] = bool(
            shutil.which("systemd-inhibit") and list(Path("/proc/acpi/button/lid").glob("*/state"))
        )
        caps["suspend"] = '"yes"' in suspend_future.result()
        caps["profiles"] = bool(profiles_future.result())
        caps["hostname"] = hostname_future.result()
        caps["timezone"] = timezone_future.result()
        caps["ntp"] = ntp_future.result()
        caps["locales"] = [
            v for v in locales_future.result().splitlines() if v.lower().endswith("utf8") and v != "C.utf8"
        ]
        caps["snapshots"] = [c for c, fut in snapshot_futures.items() if fut.result()]
        caps["connections"] = connections_future.result() if connections_future else []
        caps["schemas"] = {
            key: value for key, fut in schema_futures.items() if (value := fut.result()) is not None
        }
    return caps
