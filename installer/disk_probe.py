from __future__ import annotations

import json
import re
import subprocess
from pathlib import Path
from typing import Any

LIVE_MOUNT_PREFIXES: tuple[str, ...] = (
    "/run/archiso",
    "/lib/live",
)


def parent_disk_path(device_path: str) -> str:
    clean = device_path.rstrip("/")
    nvme_match = re.match(r"^(/dev/(?:nvme\d+n\d+|mmcblk\d+|loop\d+))p\d+$", clean)
    if nvme_match:
        return nvme_match.group(1)
    generic_match = re.match(r"^(/dev/[a-zA-Z]+)\d+$", clean)
    if generic_match:
        return generic_match.group(1)
    return clean


def list_block_devices(lsblk_json: str | None = None) -> list[dict[str, Any]]:
    if lsblk_json is None:
        try:
            proc = subprocess.run(
                [
                    "lsblk",
                    "-J",
                    "-o",
                    "NAME,PATH,SIZE,TYPE,FSTYPE,PARTTYPENAME,MOUNTPOINT,MODEL,TRAN,LABEL,RM",
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            lsblk_json = proc.stdout
        except OSError:
            return []
    if not lsblk_json.strip():
        return []
    try:
        data = json.loads(lsblk_json)
    except json.JSONDecodeError:
        return []
    devices = data.get("blockdevices", [])
    return devices if isinstance(devices, list) else []


def _is_live_mountpoint(mp: str | None) -> bool:
    if not mp:
        return False
    if mp == "/":
        return True
    return any(mp.startswith(prefix) for prefix in LIVE_MOUNT_PREFIXES)


def _node_is_live_boot(node: dict[str, Any]) -> bool:
    if _is_live_mountpoint(node.get("mountpoint")):
        return True
    mountpoints = node.get("mountpoints")
    if isinstance(mountpoints, list) and any(_is_live_mountpoint(mp) for mp in mountpoints):
        return True
    if str(node.get("fstype") or "").lower() == "iso9660":
        return True
    for child in node.get("children") or []:
        if isinstance(child, dict) and _node_is_live_boot(child):
            return True
    return False


def _read_proc_mounts() -> str:
    mounts_path = Path("/proc/mounts")
    if mounts_path.is_file():
        return mounts_path.read_text(encoding="utf-8", errors="ignore")
    return ""


def detect_live_boot_disks(
    devices: list[dict[str, Any]] | None = None,
    mounts_text: str | None = None,
) -> set[str]:
    excluded: set[str] = set()
    dev_list = list_block_devices() if devices is None else devices
    for dev in dev_list:
        if not isinstance(dev, dict):
            continue
        dev_path = str(dev.get("path") or (f"/dev/{dev['name']}" if dev.get("name") else ""))
        if dev_path and _node_is_live_boot(dev):
            excluded.add(parent_disk_path(dev_path))

    text = _read_proc_mounts() if mounts_text is None else mounts_text
    for line in text.splitlines():
        parts = line.split()
        if len(parts) < 2:
            continue
        source, target = parts[0], parts[1]
        if source.startswith("/dev/") and _is_live_mountpoint(target):
            excluded.add(parent_disk_path(source))

    return excluded


def _infer_transport(dev: dict[str, Any]) -> str:
    tran = str(dev.get("tran") or "").strip().lower()
    if tran:
        return tran
    name = str(dev.get("name") or "").lower()
    if name.startswith("nvme"):
        return "nvme"
    if name.startswith("vd"):
        return "virtio"
    if name.startswith("mmcblk"):
        return "mmc"
    if name.startswith("sd"):
        return "sata"
    return "unknown"


def list_candidate_disks(
    lsblk_json: str | None = None,
    mounts_text: str | None = None,
) -> list[dict[str, Any]]:
    devices = list_block_devices(lsblk_json=lsblk_json)
    live_disks = detect_live_boot_disks(devices=devices, mounts_text=mounts_text)
    candidates: list[dict[str, Any]] = []

    for dev in devices:
        if not isinstance(dev, dict):
            continue
        if str(dev.get("type") or "").lower() != "disk":
            continue
        name = str(dev.get("name") or "")
        path = str(dev.get("path") or (f"/dev/{name}" if name else ""))
        if not path or path in live_disks:
            continue
        partitions: list[dict[str, Any]] = []
        for child in dev.get("children") or []:
            if not isinstance(child, dict):
                continue
            cname = str(child.get("name") or "")
            cpath = str(child.get("path") or (f"/dev/{cname}" if cname else ""))
            if not cpath:
                continue
            partitions.append(
                {
                    "path": cpath,
                    "size": str(child.get("size") or ""),
                    "fstype": str(child.get("fstype") or ""),
                    "label": str(child.get("label") or child.get("parttypename") or ""),
                }
            )
        candidates.append(
            {
                "path": path,
                "name": name,
                "size": str(dev.get("size") or ""),
                "model": str(dev.get("model") or "").strip(),
                "transport": _infer_transport(dev),
                "partitions": partitions,
            }
        )

    return candidates
