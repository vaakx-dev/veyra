from __future__ import annotations

import json
import re
import shlex
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Any

BTRFS_SUBVOLUMES: tuple[tuple[str, str], ...] = (
    ("@", "/"),
    ("@home", "/home"),
    ("@snapshots", "/.snapshots"),
    ("@log", "/var/log"),
    ("@pkg", "/var/cache/pacman/pkg"),
)

BTRFS_HOME_SNAPSHOT_SUBVOLUME: tuple[str, str] = ("@home_snapshots", "/home/.snapshots")

BTRFS_MOUNT_OPTS = "noatime,compress=zstd:1"

LIVE_MOUNT_PREFIXES: tuple[str, ...] = (
    "/run/archiso",
    "/lib/live",
)


@dataclass(frozen=True)
class DiskPlan:
    mode: str
    target_disk: str
    efi_partition: str
    root_partition: str
    mount_root: str
    format_efi: bool
    subvolumes: tuple[tuple[str, str], ...]
    mount_options: str
    commands: tuple[list[str], ...]
    snapper_config: str
    snapper_home_config: str | None = None

    def formatted_commands(self) -> list[str]:
        return [shlex.join(cmd) for cmd in self.commands]

    def to_dict(self) -> dict[str, Any]:
        return {
            "mode": self.mode,
            "target_disk": self.target_disk,
            "efi_partition": self.efi_partition,
            "root_partition": self.root_partition,
            "mount_root": self.mount_root,
            "format_efi": self.format_efi,
            "subvolumes": [list(pair) for pair in self.subvolumes],
            "mount_options": self.mount_options,
            "commands": [list(cmd) for cmd in self.commands],
            "snapper_config": self.snapper_config,
            "snapper_home_config": self.snapper_home_config,
        }


def partition_path(disk: str, number: int) -> str:
    clean = disk.rstrip("/")
    if re.search(r"\d$", clean):
        return f"{clean}p{number}"
    return f"{clean}{number}"


def parent_disk_path(device_path: str) -> str:
    clean = device_path.rstrip("/")
    nvme_match = re.match(r"^(/dev/(?:nvme\d+n\d+|mmcblk\d+|loop\d+))p\d+$", clean)
    if nvme_match:
        return nvme_match.group(1)
    generic_match = re.match(r"^(/dev/[a-zA-Z]+)\d+$", clean)
    if generic_match:
        return generic_match.group(1)
    return clean


def render_snapper_root_config() -> str:
    lines = [
        'SUBVOLUME="/"',
        'FSTYPE="btrfs"',
        'QGROUP=""',
        'SPACE_LIMIT="0.5"',
        'FREE_LIMIT="0.2"',
        'ALLOW_USERS=""',
        'ALLOW_GROUPS="wheel"',
        'SYNC_ACL="no"',
        'BACKGROUND_COMPARISON="yes"',
        'NUMBER_CLEANUP="yes"',
        'NUMBER_MIN_AGE="1800"',
        'NUMBER_LIMIT="25"',
        'NUMBER_LIMIT_IMPORTANT="10"',
        'TIMELINE_CREATE="yes"',
        'TIMELINE_CLEANUP="yes"',
        'TIMELINE_MIN_AGE="1800"',
        'TIMELINE_LIMIT_HOURLY="5"',
        'TIMELINE_LIMIT_DAILY="7"',
        'TIMELINE_LIMIT_WEEKLY="0"',
        'TIMELINE_LIMIT_MONTHLY="0"',
        'TIMELINE_LIMIT_YEARLY="0"',
        'EMPTY_PRE_POST_CLEANUP="yes"',
        'EMPTY_PRE_POST_MIN_AGE="1800"',
    ]
    return "\n".join(lines) + "\n"


def render_snapper_home_config() -> str:
    lines = [
        'SUBVOLUME="/home"',
        'FSTYPE="btrfs"',
        'QGROUP=""',
        'SPACE_LIMIT="0.5"',
        'FREE_LIMIT="0.2"',
        'ALLOW_USERS=""',
        'ALLOW_GROUPS="wheel"',
        'SYNC_ACL="no"',
        'BACKGROUND_COMPARISON="yes"',
        'NUMBER_CLEANUP="yes"',
        'NUMBER_MIN_AGE="1800"',
        'NUMBER_LIMIT="10"',
        'NUMBER_LIMIT_IMPORTANT="5"',
        'TIMELINE_CREATE="yes"',
        'TIMELINE_CLEANUP="yes"',
        'TIMELINE_MIN_AGE="1800"',
        'TIMELINE_LIMIT_HOURLY="3"',
        'TIMELINE_LIMIT_DAILY="5"',
        'TIMELINE_LIMIT_WEEKLY="0"',
        'TIMELINE_LIMIT_MONTHLY="0"',
        'TIMELINE_LIMIT_YEARLY="0"',
        'EMPTY_PRE_POST_CLEANUP="yes"',
        'EMPTY_PRE_POST_MIN_AGE="1800"',
    ]
    return "\n".join(lines) + "\n"


def build_disk_plan(
    mode: str,
    target_disk: str = "",
    efi_partition: str = "",
    root_partition: str = "",
    mount_root: str = "/mnt",
    enable_home_snapshots: bool = True,
) -> DiskPlan:
    if mode not in ("dual-boot", "full-disk"):
        raise ValueError(f"Unsupported disk mode: {mode}")

    mount_base = mount_root.rstrip("/") or "/mnt"
    commands: list[list[str]] = []

    if mode == "dual-boot":
        if not efi_partition or not root_partition:
            raise ValueError("dual-boot mode requires both efi_partition and root_partition")
        if efi_partition == root_partition:
            raise ValueError("efi_partition and root_partition must be distinct")
        format_efi = False
        resolved_disk = target_disk or parent_disk_path(root_partition)
        commands.append(["mkfs.btrfs", "-f", "-L", "VEYRA_ROOT", root_partition])
    else:
        if not target_disk:
            raise ValueError("full-disk mode requires target_disk")
        resolved_disk = target_disk
        efi_partition = efi_partition or partition_path(target_disk, 1)
        root_partition = root_partition or partition_path(target_disk, 2)
        format_efi = True
        commands.extend(
            [
                ["sgdisk", "--zap-all", target_disk],
                ["sgdisk", "-n", "1:0:+1G", "-t", "1:ef00", "-c", "1:VEYRA_EFI", target_disk],
                ["sgdisk", "-n", "2:0:0", "-t", "2:8300", "-c", "2:VEYRA_ROOT", target_disk],
                ["partprobe", target_disk],
                ["udevadm", "settle"],
                ["mkfs.fat", "-F", "32", "-n", "VEYRA_EFI", efi_partition],
                ["mkfs.btrfs", "-f", "-L", "VEYRA_ROOT", root_partition],
            ]
        )

    subvolumes = (
        (*BTRFS_SUBVOLUMES, BTRFS_HOME_SNAPSHOT_SUBVOLUME)
        if enable_home_snapshots
        else BTRFS_SUBVOLUMES
    )

    commands.append(["mount", root_partition, mount_base])
    for subvol, _ in subvolumes:
        commands.append(["btrfs", "subvolume", "create", f"{mount_base}/{subvol}"])
    commands.append(["umount", mount_base])

    commands.append(["mount", "-o", f"{BTRFS_MOUNT_OPTS},subvol=@", root_partition, mount_base])

    top_level_subvols = [pair for pair in BTRFS_SUBVOLUMES if pair[0] != "@"]
    mount_dirs = [f"{mount_base}{target}" for _, target in top_level_subvols]
    mount_dirs.append(f"{mount_base}/boot")
    commands.append(["mkdir", "-p", *mount_dirs])

    for subvol, target in top_level_subvols:
        commands.append(
            ["mount", "-o", f"{BTRFS_MOUNT_OPTS},subvol={subvol}", root_partition, f"{mount_base}{target}"]
        )

    if enable_home_snapshots:
        home_snap_subvol, home_snap_target = BTRFS_HOME_SNAPSHOT_SUBVOLUME
        commands.append(["mkdir", "-p", f"{mount_base}{home_snap_target}"])
        commands.append(
            [
                "mount",
                "-o",
                f"{BTRFS_MOUNT_OPTS},subvol={home_snap_subvol}",
                root_partition,
                f"{mount_base}{home_snap_target}",
            ]
        )

    commands.append(["mount", efi_partition, f"{mount_base}/boot"])

    return DiskPlan(
        mode=mode,
        target_disk=resolved_disk,
        efi_partition=efi_partition,
        root_partition=root_partition,
        mount_root=mount_base,
        format_efi=format_efi,
        subvolumes=subvolumes,
        mount_options=BTRFS_MOUNT_OPTS,
        commands=tuple(commands),
        snapper_config=render_snapper_root_config(),
        snapper_home_config=render_snapper_home_config() if enable_home_snapshots else None,
    )


def execute_disk_plan(plan: DiskPlan, dry_run: bool = False) -> list[str]:
    rendered = plan.formatted_commands()
    if dry_run:
        return rendered
    for cmd in plan.commands:
        subprocess.run(cmd, check=True)
    return rendered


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
