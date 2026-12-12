from __future__ import annotations

import ipaddress
import json
import math
import os
import re
import shutil
import struct
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import urlsplit

from cli.desktop import bindings, change_shortcut
from cli.paths import REPO_ROOT
from cli.process import read, run

PROFILE_BUS = "org.freedesktop.UPower.PowerProfiles"
PROFILE_PATH = "/org/freedesktop/UPower/PowerProfiles"
SCHEMAS = {
    "camera": ("org.gnome.desktop.privacy", "disable-camera"),
    "microphone": ("org.gnome.desktop.privacy", "disable-microphone"),
    "location": ("org.gnome.system.location", "enabled"),
    "systemSounds": ("org.gnome.desktop.sound", "event-sounds"),
    "proxy": ("org.gnome.system.proxy", "mode"),
    "proxyHost": ("org.gnome.system.proxy.http", "host"),
    "proxyPort": ("org.gnome.system.proxy.http", "port"),
    "proxyUrl": ("org.gnome.system.proxy", "autoconfig-url"),
}
NM_FIELDS = {
    "auto": "connection.autoconnect",
    "metered": "connection.metered",
    "private": "802-11-wireless.cloned-mac-address",
    "dns": "ipv4.dns",
    "ignoreDns": "ipv4.ignore-auto-dns",
    "method": "ipv4.method",
    "address": "ipv4.addresses",
    "gateway": "ipv4.gateway",
}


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


def inputs():
    paths = list(Path("/sys/class/input").glob("event*"))
    flags = set()
    if paths:
        with ThreadPoolExecutor(max_workers=min(8, len(paths))) as pool:
            for output in pool.map(
                lambda path: read("udevadm", "info", "-q", "property", "-p", str(path)),
                paths,
            ):
                flags.update(output.splitlines())
    return {name: f"ID_INPUT_{name.upper()}=1" in flags for name in ("keyboard", "mouse", "touchpad")}


def thresholds(root=Path("/sys/class/power_supply")):
    found = {}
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


def charge_limit(battery: str, value: str) -> None:
    info = thresholds().get(battery)
    if not info or value not in ("80", "90", "100") or int(value) < info["minimum"]:
        raise ValueError("Unsupported charge threshold")
    path = Path("/sys/class/power_supply") / battery / "charge_control_end_threshold"
    run(str(REPO_ROOT / "cli/veyra"), "request", "/usr/bin/tee", str(path), timeout=120, data=value + "\n")
    if int(path.read_text()) != int(value):
        raise ValueError("The battery did not accept that limit")


def profiles() -> list[dict[str, str]]:
    text = read("nmcli", "-t", "-f", "UUID,TYPE,NAME,DEVICE", "connection", "show")
    result = []
    for line in text.splitlines():
        match = re.fullmatch(
            r"([\da-f-]{36}):(802-11-wireless|802-3-ethernet|vpn|wireguard):(.+):([^:]*)", line
        )
        if not match:
            continue
        uuid, kind, name, device = match.groups()
        result.append({"uuid": uuid, "kind": kind, "name": name.replace(r"\:", ":"), "device": device})
    return sorted(result, key=lambda item: not item["device"])


def network(uuid: str) -> dict[str, str]:
    profile = next(p for p in profiles() if p["uuid"] == uuid)
    fields = {k: v for k, v in NM_FIELDS.items() if k != "private" or profile["kind"] == "802-11-wireless"}
    output = run(
        "nmcli", "-e", "no", "-g", ",".join(fields.values()), "connection", "show", "uuid", uuid, strip=False
    )
    lines = output.removesuffix("\n").split("\n") if output else []
    values = lines + [""] * max(0, len(fields) - len(lines))
    return dict(zip(fields, values), uuid=uuid)


def change_network(uuid: str, key: str, value: str) -> None:
    profile = next(p for p in profiles() if p["uuid"] == uuid)
    if key == "vpn" and profile["kind"] in ("vpn", "wireguard") and value in ("up", "down"):
        run("nmcli", "-w", "25", "connection", value, "uuid", uuid, timeout=30)
        return
    if key == "apply" and profile["device"]:
        run("nmcli", "device", "reapply", profile["device"])
        return
    allowed = {
        "auto": ("yes", "no"),
        "metered": ("yes", "no", "unknown"),
        "private": ("random", "permanent", "stable"),
        "ignoreDns": ("yes", "no"),
    }
    if key in allowed and value in allowed[key]:
        params = [NM_FIELDS[key], value]
    elif key == "dns":
        try:
            addresses = [str(ipaddress.IPv4Address(s.strip())) for s in value.split(",") if s.strip()]
        except ValueError as exc:
            raise ValueError("Enter valid comma-separated IPv4 DNS addresses") from exc
        params = ["ipv4.dns", ",".join(addresses), "ipv4.ignore-auto-dns", "yes" if addresses else "no"]
    elif key == "ip":
        if not value:
            params = ["ipv4.method", "auto", "ipv4.gateway", "", "ipv4.addresses", ""]
        else:
            address, _, gateway = value.partition(",")
            if "/" not in address:
                raise ValueError("Include a prefix, for example 192.168.1.20/24")
            try:
                parsed_address = str(ipaddress.IPv4Interface(address.strip()))
            except ValueError as exc:
                raise ValueError("Enter a valid IPv4 address with prefix, for example 192.168.1.20/24") from exc
            try:
                parsed_gateway = str(ipaddress.IPv4Address(gateway.strip())) if gateway.strip() else ""
            except ValueError as exc:
                raise ValueError("Enter a valid IPv4 gateway address") from exc
            params = [
                "ipv4.method",
                "manual",
                "ipv4.addresses",
                parsed_address,
                "ipv4.gateway",
                parsed_gateway,
            ]
    else:
        raise ValueError("Unsupported network change")
    run("nmcli", "connection", "modify", "uuid", uuid, *params)


def read_schema(schema: tuple[str, str]) -> str | None:
    if read("gsettings", "writable", *schema) == "true":
        return read("gsettings", "get", *schema).strip("'")
    return None


def capabilities() -> dict:
    search_path = os.getenv("PATH", "") + ":" + str(Path.home() / ".local/bin")
    cmds = (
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
    has_cmd = {cmd: bool(shutil.which(cmd, path=search_path)) for cmd in cmds}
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
        connections_future = pool.submit(profiles) if has_cmd["nmcli"] else None
        schema_futures = (
            {key: pool.submit(read_schema, schema) for key, schema in schema_targets.items()}
            if has_gsettings
            else {}
        )

        caps = input_future.result()
        caps["camera"] = any(Path("/sys/class/video4linux").glob("video*"))
        caps["gio"] = bool(shutil.which("gio"))
        caps["region"] = os.getenv("LC_TIME") or os.getenv("LANG", "")
        caps["language"] = os.getenv("LANG", "")
        caps.update(has_cmd)
        caps["thresholds"] = thresholds() if shutil.which("pkexec") else {}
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


def system_change(key: str, value: str) -> None:
    if key in ("stickykeys-enable", "slowkeys-enable") and value in ("true", "false"):
        run("gsettings", "set", "org.gnome.desktop.a11y.keyboard", key, value)
    elif key in SCHEMAS:
        if key == "proxy":
            if value not in ("none", "auto", "manual"):
                raise ValueError("Invalid proxy type")
        elif key == "proxyHost":
            if not re.fullmatch(r"[a-zA-Z0-9.-]+", value):
                raise ValueError("Enter a hostname")
        elif key == "proxyPort":
            try:
                port = int(value)
            except ValueError as exc:
                raise ValueError("Enter a valid port") from exc
            if not 1 <= port <= 65535:
                raise ValueError("Enter a valid port")
        elif key == "proxyUrl":
            if urlsplit(value).scheme not in ("http", "https"):
                raise ValueError("Enter a valid proxy URL")
        elif value not in ("true", "false"):
            raise ValueError("Invalid switch")
        run("gsettings", "set", *SCHEMAS[key], value)
    elif key == "hostname" and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9.-]{0,62}", value):
        run("hostnamectl", "set-hostname", value, timeout=100)
    elif key == "timezone" and value in run("timedatectl", "list-timezones").splitlines():
        run("timedatectl", "set-timezone", value, timeout=100)
    elif key == "ntp" and value in ("true", "false"):
        run("timedatectl", "set-ntp", value, timeout=100)
    elif key in ("LANG", "LC_TIME", "LC_MEASUREMENT") and value in run("locale", "-a").splitlines():
        run("localectl", "set-locale", key + "=" + value, timeout=100)
    else:
        raise ValueError("Unsupported value")


ACTIONS = {
    "inspect": capabilities,
    "network": network,
    "modify": change_network,
    "system": system_change,
    "limit": charge_limit,
    "shortcut": change_shortcut,
    "bindings": bindings,
    "sound": play_feedback,
}


def cmd_preferences(args: list[str]) -> int:
    if not args or args[0] not in ACTIONS:
        print("Unknown setting", file=sys.stderr)
        return 1
    try:
        result = ACTIONS[args[0]](*args[1:])
    except ValueError as exc:
        print(exc, file=sys.stderr)
        return 1
    except (OSError, subprocess.SubprocessError, TypeError, StopIteration):
        print("Couldn’t apply this setting. Check permissions and device availability.", file=sys.stderr)
        return 1
    print(json.dumps(result))
    return 0
