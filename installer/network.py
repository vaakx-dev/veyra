from __future__ import annotations

import re
import subprocess
from typing import Any


def _split_nmcli_line(line: str) -> list[str]:
    parts = re.split(r"(?<!\\):", line)
    return [part.replace("\\:", ":").replace("\\\\", "\\") for part in parts]


def probe_network(nmcli_output: str | None = None) -> dict[str, Any]:
    if nmcli_output is None:
        try:
            proc = subprocess.run(
                ["nmcli", "-t", "-f", "TYPE,STATE,CONNECTION", "dev"],
                capture_output=True,
                text=True,
                check=False,
            )
            if proc.returncode != 0:
                return {"online": False, "type": "none", "active_name": ""}
            nmcli_output = proc.stdout
        except OSError:
            return {"online": False, "type": "none", "active_name": ""}

    ethernet_match: dict[str, Any] | None = None
    wifi_match: dict[str, Any] | None = None

    for raw_line in nmcli_output.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        parts = _split_nmcli_line(line)
        if len(parts) < 3:
            continue
        dev_type = parts[0].strip().lower()
        state = parts[1].strip().lower()
        conn_name = ":".join(parts[2:]).strip()
        if state != "connected":
            continue
        if dev_type == "ethernet" and ethernet_match is None:
            ethernet_match = {"online": True, "type": "ethernet", "active_name": conn_name}
        elif dev_type == "wifi" and wifi_match is None:
            wifi_match = {"online": True, "type": "wifi", "active_name": conn_name}

    if ethernet_match is not None:
        return ethernet_match
    if wifi_match is not None:
        return wifi_match
    return {"online": False, "type": "none", "active_name": ""}


def scan_wifi(nmcli_output: str | None = None) -> dict[str, Any]:
    if nmcli_output is None:
        try:
            proc = subprocess.run(
                ["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY,ACTIVE", "dev", "wifi", "list", "--rescan", "auto"],
                capture_output=True,
                text=True,
                check=False,
            )
            if proc.returncode != 0:
                return {"networks": []}
            nmcli_output = proc.stdout
        except OSError:
            return {"networks": []}

    by_ssid: dict[str, dict[str, Any]] = {}
    for raw_line in nmcli_output.splitlines():
        if not raw_line.strip():
            continue
        parts = _split_nmcli_line(raw_line)
        if len(parts) < 4:
            continue
        active_str = parts[-1].strip().lower()
        security = parts[-2].strip()
        signal_str = parts[-3].strip()
        ssid = ":".join(parts[:-3]).strip()
        if not ssid:
            continue
        try:
            signal = int(signal_str)
        except ValueError:
            signal = 0
        active = active_str in ("yes", "true", "1", "*")
        entry = {
            "ssid": ssid,
            "signal": signal,
            "security": security or "Open",
            "active": active,
        }
        existing = by_ssid.get(ssid)
        if existing is None:
            by_ssid[ssid] = entry
        elif active and not existing["active"]:
            by_ssid[ssid] = entry
        elif active == existing["active"] and signal > existing["signal"]:
            by_ssid[ssid] = entry

    networks = sorted(
        by_ssid.values(),
        key=lambda item: (not item["active"], -item["signal"], item["ssid"].lower()),
    )
    return {"networks": networks}


def connect_wifi(ssid: str, password: str = "") -> dict[str, Any]:
    if not ssid.strip():
        return {"ok": False, "error": "SSID is required"}
    cmd = ["nmcli", "dev", "wifi", "connect", ssid]
    if password:
        cmd.extend(["password", password])
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
    except OSError as exc:
        return {"ok": False, "error": str(exc)}
    if proc.returncode == 0:
        return {"ok": True, "error": ""}
    err = (proc.stderr or proc.stdout).strip() or f"nmcli exited with status {proc.returncode}"
    return {"ok": False, "error": err}
