from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

KNOWN_EFI_LOADERS: tuple[tuple[str, str], ...] = (
    ("EFI/Microsoft/Boot/bootmgfw.efi", "Windows Boot Manager"),
    ("EFI/ubuntu/grubx64.efi", "Ubuntu"),
    ("EFI/fedora/grubx64.efi", "Fedora"),
    ("EFI/debian/grubx64.efi", "Debian"),
    ("EFI/opensuse/grubx64.efi", "openSUSE"),
    ("EFI/systemd/systemd-bootx64.efi", "systemd-boot"),
)


@dataclass(frozen=True)
class BootEntry:
    name: str
    protocol: str
    path: str


@dataclass(frozen=True)
class BootloaderConfig:
    limine_conf: str
    snapper_sync_script: str
    pacman_hook: str
    install_commands: tuple[list[str], ...]
    detected_os_entries: tuple[BootEntry, ...]
    is_uefi: bool = True


def _normalize_efi_rel(path: str) -> str:
    return path.replace("\\", "/").lstrip("/")


def detect_esp_bootloaders(
    esp_root: Path | None = None,
    existing_paths: list[str] | None = None,
) -> tuple[BootEntry, ...]:
    discovered: list[str] = []
    if existing_paths is not None:
        discovered = [_normalize_efi_rel(item) for item in existing_paths]
    elif esp_root is not None and esp_root.is_dir():
        for file_path in esp_root.rglob("*.efi"):
            discovered.append(_normalize_efi_rel(str(file_path.relative_to(esp_root))))
        for file_path in esp_root.rglob("*.EFI"):
            rel = _normalize_efi_rel(str(file_path.relative_to(esp_root)))
            if rel not in discovered:
                discovered.append(rel)

    lower_map = {item.lower(): item for item in discovered}
    entries: list[BootEntry] = []
    seen_paths: set[str] = set()

    for expected_path, display_name in KNOWN_EFI_LOADERS:
        actual = lower_map.get(expected_path.lower())
        if actual and actual.lower() not in seen_paths:
            seen_paths.add(actual.lower())
            entries.append(BootEntry(name=display_name, protocol="efi_chainload", path=actual))

    return tuple(entries)


def _extract_disk_and_part(efi_partition: str) -> tuple[str, str]:
    nvme_match = re.match(r"^(/dev/(?:nvme\d+n\d+|mmcblk\d+|loop\d+))p(\d+)$", efi_partition)
    if nvme_match:
        return nvme_match.group(1), nvme_match.group(2)
    generic_match = re.match(r"^(/dev/[a-zA-Z]+)(\d+)$", efi_partition)
    if generic_match:
        return generic_match.group(1), generic_match.group(2)
    return efi_partition, "1"


def _resolve_microcode_image(
    microcode_image: str | None,
    boot_root: Path | None = None,
) -> str | None:
    if not microcode_image:
        return None
    clean_name = microcode_image.replace("\\", "/").lstrip("/")
    if not clean_name:
        return None
    if boot_root is not None and not (boot_root / clean_name).is_file():
        return None
    return clean_name


def generate_limine_conf(
    root_uuid: str,
    microcode_image: str | None = None,
    kernel_params: tuple[str, ...] = (),
    other_entries: tuple[BootEntry, ...] = (),
    timeout: int = 5,
    boot_root: Path | None = None,
) -> str:
    resolved_microcode = _resolve_microcode_image(microcode_image, boot_root=boot_root)
    extra = " ".join(param for param in kernel_params if param).strip()
    base_cmdline = (
        f"root=UUID={root_uuid} rootflags=subvol=@ rw "
        "quiet loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0"
    )
    fallback_cmdline = f"root=UUID={root_uuid} rootflags=subvol=@ rw"
    if extra:
        base_cmdline = f"{base_cmdline} {extra}"
        fallback_cmdline = f"{fallback_cmdline} {extra}"

    lines: list[str] = [
        f"timeout: {timeout}",
        "interface_branding: Veyra Linux",
        "interface_branding_colour: 7",
        "",
        "/Veyra Linux",
        "    protocol: linux",
        "    kernel_path: boot():/vmlinuz-linux",
    ]
    if resolved_microcode:
        lines.append(f"    module_path: boot():/{resolved_microcode}")
    lines.extend(
        [
            "    module_path: boot():/initramfs-linux.img",
            f"    cmdline: {base_cmdline}",
            "",
            "/Veyra Linux (Fallback)",
            "    protocol: linux",
            "    kernel_path: boot():/vmlinuz-linux",
        ]
    )
    if resolved_microcode:
        lines.append(f"    module_path: boot():/{resolved_microcode}")
    lines.extend(
        [
            "    module_path: boot():/initramfs-linux-fallback.img",
            f"    cmdline: {fallback_cmdline}",
        ]
    )

    for entry in other_entries:
        rel_path = _normalize_efi_rel(entry.path)
        lines.extend(
            [
                "",
                f"/{entry.name}",
                f"    protocol: {entry.protocol}",
                f"    image_path: boot():/{rel_path}",
            ]
        )

    return "\n".join(lines) + "\n"


def generate_limine_snapper_sync_script(
    root_uuid: str,
    microcode_image: str | None = None,
    kernel_params: tuple[str, ...] = (),
) -> str:
    extra = " ".join(param for param in kernel_params if param).strip()
    clean_ucode = _resolve_microcode_image(microcode_image)
    microcode_line = (
        f'      if [[ -f "/boot/{clean_ucode}" ]]; then\n'
        f'        printf "        module_path: boot():/{clean_ucode}\\n"\n'
        "      fi\n"
        if clean_ucode
        else ""
    )
    extra_suffix = f" {extra}" if extra else ""
    return (
        "#!/usr/bin/env bash\n"
        "set -euo pipefail\n"
        'CONF="/boot/limine/limine.conf"\n'
        'SNAP_DIR="/.snapshots"\n'
        f'ROOT_UUID="{root_uuid}"\n'
        'TMP_CONF="$(mktemp)"\n'
        'if [[ ! -f "${CONF}" ]]; then\n'
        "  exit 0\n"
        "fi\n"
        "awk '\n"
        '  /^\\/Veyra Linux \\(Snapshots\\)$/ { skip=1; next }\n'
        '  skip && /^\\// { skip=0 }\n'
        "  !skip { print }\n"
        '\' "${CONF}" > "${TMP_CONF}"\n'
        'mapfile -t SNAPS < <(find "${SNAP_DIR}" -maxdepth 2 -type d -name snapshot 2>/dev/null | sort -V -r | head -n 10)\n'
        'if [[ ${#SNAPS[@]} -gt 0 ]]; then\n'
        "  {\n"
        '    printf "\\n/Veyra Linux (Snapshots)\\n"\n'
        '    for snap in "${SNAPS[@]}"; do\n'
        '      num="$(basename "$(dirname "${snap}")")"\n'
        '      printf "    /Snapshot %s\\n" "${num}"\n'
        '      printf "        protocol: linux\\n"\n'
        '      printf "        kernel_path: boot():/vmlinuz-linux\\n"\n'
        f"{microcode_line}"
        '      printf "        module_path: boot():/initramfs-linux.img\\n"\n'
        f'      printf "        cmdline: root=UUID=%s rootflags=subvol=@snapshots/%s/snapshot rw{extra_suffix}\\n" "${{ROOT_UUID}}" "${{num}}"\n'
        "    done\n"
        '  } >> "${TMP_CONF}"\n'
        "fi\n"
        'mv "${TMP_CONF}" "${CONF}"\n'
    )


def generate_limine_pacman_hook() -> str:
    return (
        "[Trigger]\n"
        "Operation = Upgrade\n"
        "Operation = Install\n"
        "Operation = Remove\n"
        "Type = Package\n"
        "Target = linux\n"
        "Target = limine\n"
        "Target = snapper\n"
        "\n"
        "[Action]\n"
        "Description = Sync Btrfs snapshots to Limine\n"
        "When = PostTransaction\n"
        "Exec = /usr/local/bin/limine-snapper-sync\n"
    )


def build_bootloader_config(
    root_uuid: str,
    efi_partition: str,
    mount_root: str = "/mnt",
    microcode_image: str | None = None,
    kernel_params: tuple[str, ...] = (),
    esp_root: Path | None = None,
    existing_esp_paths: list[str] | None = None,
    timeout: int = 5,
    is_uefi: bool | None = None,
    mode: str = "dual-boot",
    target_disk: str = "",
    boot_root: Path | None = None,
) -> BootloaderConfig:
    mount_base = mount_root.rstrip("/") or "/mnt"
    uefi_enabled = Path("/sys/firmware/efi").is_dir() if is_uefi is None else bool(is_uefi)
    other_entries = detect_esp_bootloaders(esp_root=esp_root, existing_paths=existing_esp_paths)
    effective_boot_root = boot_root if boot_root is not None else esp_root
    resolved_microcode = _resolve_microcode_image(microcode_image, boot_root=effective_boot_root)
    limine_conf = generate_limine_conf(
        root_uuid=root_uuid,
        microcode_image=resolved_microcode,
        kernel_params=kernel_params,
        other_entries=other_entries,
        timeout=timeout,
    )
    snapper_sync_script = generate_limine_snapper_sync_script(
        root_uuid=root_uuid,
        microcode_image=resolved_microcode,
        kernel_params=kernel_params,
    )
    pacman_hook = generate_limine_pacman_hook()
    disk_dev, part_num = _extract_disk_and_part(efi_partition)
    resolved_disk = target_disk or disk_dev

    commands: list[list[str]] = []
    if uefi_enabled:
        commands.append(["mkdir", "-p", f"{mount_base}/boot/EFI/limine", f"{mount_base}/boot/limine"])
        commands.append(
            ["cp", f"{mount_base}/usr/share/limine/BOOTX64.EFI", f"{mount_base}/boot/EFI/limine/BOOTX64.EFI"]
        )
        if mode == "full-disk":
            commands.append(["mkdir", "-p", f"{mount_base}/boot/EFI/BOOT"])
            commands.append(
                ["cp", f"{mount_base}/usr/share/limine/BOOTX64.EFI", f"{mount_base}/boot/EFI/BOOT/BOOTX64.EFI"]
            )
        commands.append(
            [
                "efibootmgr",
                "--create",
                "--disk",
                disk_dev,
                "--part",
                part_num,
                "--loader",
                "\\EFI\\limine\\BOOTX64.EFI",
                "--label",
                "Veyra Linux",
                "--unicode",
            ]
        )
    else:
        commands.append(["mkdir", "-p", f"{mount_base}/boot/limine"])
        commands.append(
            ["cp", f"{mount_base}/usr/share/limine/limine-bios.sys", f"{mount_base}/boot/limine/limine-bios.sys"]
        )
        commands.append(["arch-chroot", mount_base, "limine", "bios-install", resolved_disk])

    return BootloaderConfig(
        limine_conf=limine_conf,
        snapper_sync_script=snapper_sync_script,
        pacman_hook=pacman_hook,
        install_commands=tuple(commands),
        detected_os_entries=other_entries,
        is_uefi=uefi_enabled,
    )
