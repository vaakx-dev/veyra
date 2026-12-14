from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from installer.disk_probe import list_candidate_disks
from installer.hardware import HardwareProfile, detect_hardware
from installer.network import probe_network
from installer.tui_common import DEFAULT_KEYMAPS, is_app_available

FALLBACK_TIMEZONES: tuple[str, ...] = (
    "UTC",
    "America/New_York",
    "America/Chicago",
    "America/Denver",
    "America/Los_Angeles",
    "America/Toronto",
    "America/Sao_Paulo",
    "Europe/London",
    "Europe/Berlin",
    "Europe/Paris",
    "Europe/Madrid",
    "Europe/Rome",
    "Europe/Amsterdam",
    "Europe/Stockholm",
    "Europe/Warsaw",
    "Asia/Dubai",
    "Asia/Kolkata",
    "Asia/Singapore",
    "Asia/Shanghai",
    "Asia/Seoul",
    "Asia/Tokyo",
    "Australia/Sydney",
    "Australia/Melbourne",
    "Pacific/Auckland",
)


def load_base_packages(repo_root: Path) -> list[str]:
    packages_path = repo_root / "base" / "packages.txt"
    packages: list[str] = []
    for line in packages_path.read_text(encoding="utf-8").splitlines():
        token = line.strip()
        if token and token not in packages:
            packages.append(token)
    return packages


def load_app_catalog(repo_root: Path) -> list[dict[str, Any]]:
    catalog_path = repo_root / "apps" / "catalog.json"
    data = json.loads(catalog_path.read_text(encoding="utf-8"))
    apps = data.get("apps", [])
    return apps if isinstance(apps, list) else []


def list_timezones(zoneinfo_dir: Path | None = None) -> list[str]:
    base = Path("/usr/share/zoneinfo") if zoneinfo_dir is None else zoneinfo_dir
    tab_file = base / "zone1970.tab"
    if tab_file.is_file():
        zones: list[str] = ["UTC"]
        seen: set[str] = {"UTC"}
        for raw_line in tab_file.read_text(encoding="utf-8", errors="ignore").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) >= 3:
                tz = parts[2].strip()
                if tz and tz not in seen:
                    seen.add(tz)
                    zones.append(tz)
        if len(zones) > 1:
            return ["UTC", *sorted(zones[1:])]
    return list(FALLBACK_TIMEZONES)


def build_probe_payload(
    repo_root: Path,
    hardware: HardwareProfile | None = None,
    lsblk_json: str | None = None,
    mounts_text: str | None = None,
    nmcli_output: str | None = None,
    zoneinfo_dir: Path | None = None,
) -> dict[str, Any]:
    hw = hardware or detect_hardware()
    disks = list_candidate_disks(lsblk_json=lsblk_json, mounts_text=mounts_text)
    network = probe_network(nmcli_output=nmcli_output)
    catalog = load_app_catalog(repo_root)
    apps = [
        {
            "id": str(app.get("id", "")),
            "name": str(app.get("name", "")),
            "category": str(app.get("category", "")),
            "source": str(app.get("method", "")),
            "description": str(app.get("description", "")),
            "available": is_app_available(app),
        }
        for app in catalog
        if isinstance(app, dict) and app.get("id")
    ]
    return {
        "hardware": {
            "cpu_vendor": hw.cpu_vendor,
            "gpu_vendors": list(hw.gpu_vendors),
            "is_laptop": hw.is_laptop,
            "is_uefi": hw.is_uefi,
        },
        "disks": disks,
        "network": network,
        "timezones": list_timezones(zoneinfo_dir=zoneinfo_dir),
        "keymaps": list(DEFAULT_KEYMAPS),
        "apps": apps,
    }


def filter_opt_in_apps(
    requested_ids: list[str],
    catalog: list[dict[str, Any]],
) -> tuple[list[dict[str, Any]], list[dict[str, str]]]:
    by_id = {app["id"]: app for app in catalog if isinstance(app, dict) and "id" in app}
    selected: list[dict[str, Any]] = []
    skipped: list[dict[str, str]] = []
    seen: set[str] = set()

    for app_id in requested_ids:
        if app_id in seen:
            continue
        seen.add(app_id)
        app = by_id.get(app_id)
        if app is None:
            skipped.append({"id": app_id, "reason": "unknown app"})
            continue
        if not is_app_available(app):
            skipped.append({"id": app_id, "reason": "unavailable placeholder"})
            continue
        selected.append(app)

    return selected, skipped
