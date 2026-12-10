from __future__ import annotations

import json
import re
import shlex
import subprocess
from dataclasses import dataclass
from typing import Any

BTRFS_SUBVOLUMES: tuple[tuple[str, str], ...] = (
    ("@", "/"),
    ("@home", "/home"),
    ("@snapshots", "/.snapshots"),
    ("@log", "/var/log"),
    ("@pkg", "/var/cache/pacman/pkg"),
)

BTRFS_MOUNT_OPTS = "noatime,compress=zstd:1"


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
        }


def partition_path(disk: str, number: int) -> str:
    clean = disk.rstrip("/")
    if re.search(r"\d$", clean):
        return f"{clean}p{number}"
    return f"{clean}{number}"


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


def build_disk_plan(
    mode: str,
    target_disk: str = "",
    efi_partition: str = "",
    root_partition: str = "",
    mount_root: str = "/mnt",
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
        resolved_disk = target_disk or re.sub(r"p?\d+$", "", root_partition)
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
                ["mkfs.fat", "-F", "32", "-n", "VEYRA_EFI", efi_partition],
                ["mkfs.btrfs", "-f", "-L", "VEYRA_ROOT", root_partition],
            ]
        )

    commands.append(["mount", root_partition, mount_base])
    for subvol, _ in BTRFS_SUBVOLUMES:
        commands.append(["btrfs", "subvolume", "create", f"{mount_base}/{subvol}"])
    commands.append(["umount", mount_base])

    commands.append(["mount", "-o", f"{BTRFS_MOUNT_OPTS},subvol=@", root_partition, mount_base])

    mount_dirs = [f"{mount_base}{target}" for subvol, target in BTRFS_SUBVOLUMES if subvol != "@"]
    mount_dirs.append(f"{mount_base}/boot")
    commands.append(["mkdir", "-p", *mount_dirs])

    for subvol, target in BTRFS_SUBVOLUMES:
        if subvol == "@":
            continue
        commands.append(
            ["mount", "-o", f"{BTRFS_MOUNT_OPTS},subvol={subvol}", root_partition, f"{mount_base}{target}"]
        )

    commands.append(["mount", efi_partition, f"{mount_base}/boot"])

    return DiskPlan(
        mode=mode,
        target_disk=resolved_disk,
        efi_partition=efi_partition,
        root_partition=root_partition,
        mount_root=mount_base,
        format_efi=format_efi,
        subvolumes=BTRFS_SUBVOLUMES,
        mount_options=BTRFS_MOUNT_OPTS,
        commands=tuple(commands),
        snapper_config=render_snapper_root_config(),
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
                ["lsblk", "-J", "-o", "NAME,PATH,SIZE,TYPE,FSTYPE,PARTTYPENAME,MOUNTPOINT,MODEL"],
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
