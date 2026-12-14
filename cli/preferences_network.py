from __future__ import annotations

import ipaddress
import re
from collections.abc import Callable

from cli.process import read, run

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

ALLOWED_VALUES = {
    "auto": ("yes", "no"),
    "metered": ("yes", "no", "unknown"),
    "private": ("random", "permanent", "stable"),
    "ignoreDns": ("yes", "no"),
}


def profiles() -> list[dict[str, str]]:
    text = read("nmcli", "-t", "-f", "UUID,TYPE,NAME,DEVICE", "connection", "show")
    result = []
    for line in text.splitlines():
        match = re.fullmatch(
            r"([\da-f-]{36}):(802-11-wireless|802-3-ethernet|vpn|wireguard):(.+):([^:]*)",
            line,
        )
        if not match:
            continue
        uuid, kind, name, device = match.groups()
        result.append({"uuid": uuid, "kind": kind, "name": name.replace(r"\:", ":"), "device": device})
    return sorted(result, key=lambda item: not item["device"])


def network(
    uuid: str,
    *,
    list_profiles: Callable[[], list[dict[str, str]]] = profiles,
    run_cmd: Callable[..., str] = run,
) -> dict[str, str]:
    profile = next(p for p in list_profiles() if p["uuid"] == uuid)
    fields = {k: v for k, v in NM_FIELDS.items() if k != "private" or profile["kind"] == "802-11-wireless"}
    output = run_cmd(
        "nmcli", "-e", "no", "-g", ",".join(fields.values()), "connection", "show", "uuid", uuid, strip=False
    )
    lines = output.removesuffix("\n").split("\n") if output else []
    values = lines + [""] * max(0, len(fields) - len(lines))
    return dict(zip(fields, values), uuid=uuid)


def _dns_params(value: str) -> list[str]:
    try:
        addresses = [str(ipaddress.IPv4Address(s.strip())) for s in value.split(",") if s.strip()]
    except ValueError as exc:
        raise ValueError("Enter valid comma-separated IPv4 DNS addresses") from exc
    return ["ipv4.dns", ",".join(addresses), "ipv4.ignore-auto-dns", "yes" if addresses else "no"]


def _ip_params(value: str) -> list[str]:
    if not value:
        return ["ipv4.method", "auto", "ipv4.gateway", "", "ipv4.addresses", ""]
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
    return [
        "ipv4.method",
        "manual",
        "ipv4.addresses",
        parsed_address,
        "ipv4.gateway",
        parsed_gateway,
    ]


def change_network(
    uuid: str,
    key: str,
    value: str,
    *,
    list_profiles: Callable[[], list[dict[str, str]]] = profiles,
    run_cmd: Callable[..., str] = run,
) -> None:
    profile = next(p for p in list_profiles() if p["uuid"] == uuid)
    if key == "vpn" and profile["kind"] in ("vpn", "wireguard") and value in ("up", "down"):
        run_cmd("nmcli", "-w", "25", "connection", value, "uuid", uuid, timeout=30)
        return
    if key == "apply" and profile["device"]:
        run_cmd("nmcli", "device", "reapply", profile["device"])
        return
    if key in ALLOWED_VALUES and value in ALLOWED_VALUES[key]:
        params = [NM_FIELDS[key], value]
    elif key == "dns":
        params = _dns_params(value)
    elif key == "ip":
        params = _ip_params(value)
    else:
        raise ValueError("Unsupported network change")
    run_cmd("nmcli", "connection", "modify", "uuid", uuid, *params)
