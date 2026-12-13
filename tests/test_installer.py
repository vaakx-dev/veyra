from __future__ import annotations

import io
import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from installer.bootloader import (
    build_bootloader_config,
    detect_esp_bootloaders,
    generate_limine_conf,
    generate_limine_snapper_sync_script,
)
from installer.chroot import (
    _cleanup_mount,
    add_mkinitcpio_modules,
    configure_mkinitcpio_fast_compression,
    enable_locale_in_gen,
    persist_live_nm_connections,
    set_chroot_passwords,
    strip_fstab_subvolid,
)
from installer.disk import BTRFS_MOUNT_OPTS, build_disk_plan
from installer.disk_probe import list_candidate_disks
from installer.hardware import (
    GPU_PACKAGES,
    LAPTOP_PACKAGES,
    NVIDIA_KMS_MODULES,
    detect_hardware,
)
from installer.network import probe_network, scan_wifi
from installer.offline import (
    HARDWARE_PACMAN_TIMEOUT_SECONDS,
    UNPACK_PROGRESS_END,
    UNPACK_PROGRESS_START,
    _cleanup_live_iso_files,
    _compute_unpack_progress,
    _copy_host_pacman_keyring,
    _ensure_target_kernel_and_ucode,
    _estimate_unpacked_bytes,
    _find_live_squashfs,
    _install_base_system_offline,
    _prepare_hardware_install_packages,
    _run_unsquashfs_with_progress,
)
from installer.pacman import (
    DEFAULT_MIRRORS,
    _ensure_mirrorlist,
    _ensure_pacman_keyring,
    build_pacstrap_pacman_conf,
    enable_multilib_in_pacman_conf,
    set_pacman_parallel_downloads,
)
from installer.plan import build_install_plan
from installer.probe import load_app_catalog, load_base_packages
from installer.runner import _run_logged
from installer.tui import run_tui_wizard
from installer.veyra_install import execute_install_plan


class TestHardwareDetection(unittest.TestCase):
    def test_amd_nvidia_laptop(self) -> None:
        cpuinfo = "processor\t: 0\nvendor_id\t: AuthenticAMD\nmodel name\t: AMD Ryzen 7 7840HS\n"
        lspci = (
            "01:00.0 3D controller: NVIDIA Corporation AD107M [GeForce RTX 4060 Max-Q / Mobile]\n"
            "64:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Phoenix1\n"
        )
        hw = detect_hardware(
            cpuinfo_text=cpuinfo,
            lspci_text=lspci,
            power_supply_entries=["AC", "BAT0"],
            backlight_entries=["amdgpu_bl0"],
            is_uefi=True,
        )
        self.assertEqual(hw.cpu_vendor, "amd")
        self.assertEqual(hw.microcode_package, "amd-ucode")
        self.assertEqual(hw.microcode_image, "amd-ucode.img")
        self.assertEqual(set(hw.gpu_vendors), {"amd", "nvidia"})
        self.assertTrue(hw.is_laptop)
        self.assertTrue(hw.has_battery)
        self.assertTrue(hw.has_backlight)
        self.assertTrue(hw.is_uefi)
        for pkg in (
            "amd-ucode",
            "mesa",
            "vulkan-radeon",
            "linux-headers",
            "nvidia-dkms",
            "nvidia-utils",
            "egl-wayland",
            "brightnessctl",
            "power-profiles-daemon",
            "iw",
            "bluez",
        ):
            self.assertIn(pkg, hw.packages)
        self.assertNotIn("libva-mesa-driver", hw.packages)
        self.assertEqual(hw.env_vars.get("GBM_BACKEND"), "nvidia-drm")
        self.assertEqual(hw.env_vars.get("LIBVA_DRIVER_NAME"), "nvidia")
        self.assertIn("nvidia-drm.modeset=1", hw.kernel_params)

    def test_intel_desktop(self) -> None:
        cpuinfo = "processor\t: 0\nvendor_id\t: GenuineIntel\nmodel name\t: Intel(R) Core(TM) i7-14700K\n"
        lspci = "00:02.0 VGA compatible controller: Intel Corporation Raptor Lake-S GT1 [UHD Graphics 770]\n"
        hw = detect_hardware(
            cpuinfo_text=cpuinfo,
            lspci_text=lspci,
            power_supply_entries=[],
            backlight_entries=[],
            is_uefi=True,
        )
        self.assertEqual(hw.cpu_vendor, "intel")
        self.assertEqual(hw.microcode_package, "intel-ucode")
        self.assertEqual(hw.microcode_image, "intel-ucode.img")
        self.assertEqual(hw.gpu_vendors, ("intel",))
        self.assertFalse(hw.is_laptop)
        for pkg in ("intel-ucode", "mesa", "vulkan-intel", "intel-media-driver"):
            self.assertIn(pkg, hw.packages)
        self.assertNotIn("brightnessctl", hw.packages)
        self.assertNotIn("nvidia-dkms", hw.packages)
        self.assertNotIn("linux-headers", hw.packages)
        self.assertEqual(hw.env_vars, {})

    def test_amd_desktop(self) -> None:
        cpuinfo = "processor\t: 0\nvendor_id\t: AuthenticAMD\nmodel name\t: AMD Ryzen 9 7950X\n"
        lspci = "03:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Navi 31 [Radeon RX 7900 XTX]\n"
        hw = detect_hardware(
            cpuinfo_text=cpuinfo,
            lspci_text=lspci,
            power_supply_entries=[],
            backlight_entries=[],
            is_uefi=False,
        )
        self.assertEqual(hw.cpu_vendor, "amd")
        self.assertEqual(hw.gpu_vendors, ("amd",))
        self.assertFalse(hw.is_laptop)
        self.assertFalse(hw.is_uefi)
        for pkg in ("amd-ucode", "mesa", "vulkan-radeon"):
            self.assertIn(pkg, hw.packages)
        self.assertNotIn("libva-mesa-driver", hw.packages)
        self.assertNotIn("brightnessctl", hw.packages)


class TestDiskPlanner(unittest.TestCase):
    def test_dual_boot_plan_preserves_esp_and_mounts_home_before_home_snapshots(self) -> None:
        plan = build_disk_plan(
            mode="dual-boot",
            efi_partition="/dev/nvme0n1p1",
            root_partition="/dev/nvme0n1p5",
        )
        self.assertEqual(plan.mode, "dual-boot")
        self.assertFalse(plan.format_efi)
        rendered = plan.formatted_commands()
        joined = "\n".join(rendered)
        self.assertNotIn("mkfs.fat", joined)
        self.assertNotIn("sgdisk", joined)
        self.assertNotIn("parted", joined)
        self.assertIn("mkfs.btrfs -f -L VEYRA_ROOT /dev/nvme0n1p5", joined)
        for subvol in ("@", "@home", "@snapshots", "@log", "@pkg", "@home_snapshots"):
            self.assertIn(f"btrfs subvolume create /mnt/{subvol}", joined)
            self.assertIn(f"{BTRFS_MOUNT_OPTS},subvol={subvol}", joined)

        mount_home_idx = rendered.index(
            f"mount -o {BTRFS_MOUNT_OPTS},subvol=@home /dev/nvme0n1p5 /mnt/home"
        )
        mkdir_home_snap_idx = rendered.index("mkdir -p /mnt/home/.snapshots")
        mount_home_snap_idx = rendered.index(
            f"mount -o {BTRFS_MOUNT_OPTS},subvol=@home_snapshots /dev/nvme0n1p5 /mnt/home/.snapshots"
        )
        self.assertLess(mount_home_idx, mkdir_home_snap_idx)
        self.assertLess(mkdir_home_snap_idx, mount_home_snap_idx)

        self.assertIn("mount /dev/nvme0n1p1 /mnt/boot", joined)
        self.assertIn('SUBVOLUME="/"', plan.snapper_config)
        self.assertIn('FSTYPE="btrfs"', plan.snapper_config)
        self.assertIsNotNone(plan.snapper_home_config)
        assert plan.snapper_home_config is not None
        self.assertIn('SUBVOLUME="/home"', plan.snapper_home_config)
        self.assertIn('NUMBER_LIMIT="10"', plan.snapper_home_config)
        self.assertIn('TIMELINE_LIMIT_HOURLY="3"', plan.snapper_home_config)
        self.assertIn('TIMELINE_LIMIT_DAILY="5"', plan.snapper_home_config)

    def test_disk_plan_can_disable_home_snapshots(self) -> None:
        plan = build_disk_plan(
            mode="dual-boot",
            efi_partition="/dev/nvme0n1p1",
            root_partition="/dev/nvme0n1p5",
            enable_home_snapshots=False,
        )
        joined = "\n".join(plan.formatted_commands())
        self.assertNotIn("@home_snapshots", joined)
        self.assertIsNone(plan.snapper_home_config)

    def test_full_disk_plan_creates_gpt_esp_settle_and_btrfs(self) -> None:
        plan = build_disk_plan(mode="full-disk", target_disk="/dev/nvme0n1")
        self.assertEqual(plan.mode, "full-disk")
        self.assertTrue(plan.format_efi)
        self.assertEqual(plan.efi_partition, "/dev/nvme0n1p1")
        self.assertEqual(plan.root_partition, "/dev/nvme0n1p2")
        rendered = plan.formatted_commands()
        joined = "\n".join(rendered)
        self.assertIn("sgdisk --zap-all /dev/nvme0n1", joined)
        self.assertIn("1:0:+1G", joined)
        partprobe_idx = rendered.index("partprobe /dev/nvme0n1")
        settle_idx = rendered.index("udevadm settle")
        mkfs_fat_idx = rendered.index("mkfs.fat -F 32 -n VEYRA_EFI /dev/nvme0n1p1")
        mkfs_btrfs_idx = rendered.index("mkfs.btrfs -f -L VEYRA_ROOT /dev/nvme0n1p2")
        self.assertLess(partprobe_idx, settle_idx)
        self.assertLess(settle_idx, mkfs_fat_idx)
        self.assertLess(mkfs_fat_idx, mkfs_btrfs_idx)
        for subvol in ("@", "@home", "@snapshots", "@log", "@pkg"):
            self.assertIn(f"btrfs subvolume create /mnt/{subvol}", joined)

    def test_dual_boot_rejects_identical_partitions(self) -> None:
        with self.assertRaises(ValueError):
            build_disk_plan(
                mode="dual-boot",
                efi_partition="/dev/nvme0n1p1",
                root_partition="/dev/nvme0n1p1",
            )

    def test_candidate_disks_excludes_live_usb_disk(self) -> None:
        lsblk_payload = {
            "blockdevices": [
                {
                    "name": "sda",
                    "path": "/dev/sda",
                    "size": "16G",
                    "type": "disk",
                    "model": "SanDisk Ultra",
                    "tran": "usb",
                    "children": [
                        {
                            "name": "sda1",
                            "path": "/dev/sda1",
                            "size": "4G",
                            "type": "part",
                            "fstype": "iso9660",
                            "mountpoint": "/run/archiso/bootmnt",
                            "label": "VEYRA_ISO",
                        }
                    ],
                },
                {
                    "name": "nvme0n1",
                    "path": "/dev/nvme0n1",
                    "size": "512G",
                    "type": "disk",
                    "model": "Samsung 990 Pro",
                    "tran": "nvme",
                    "children": [
                        {
                            "name": "nvme0n1p1",
                            "path": "/dev/nvme0n1p1",
                            "size": "1G",
                            "type": "part",
                            "fstype": "vfat",
                            "label": "EFI",
                        }
                    ],
                },
                {
                    "name": "loop0",
                    "path": "/dev/loop0",
                    "size": "1G",
                    "type": "loop",
                },
            ]
        }
        candidates = list_candidate_disks(
            lsblk_json=json.dumps(lsblk_payload),
            mounts_text="/dev/sda1 /run/archiso/bootmnt iso9660 ro 0 0\n",
        )
        self.assertEqual(len(candidates), 1)
        self.assertEqual(candidates[0]["path"], "/dev/nvme0n1")
        self.assertEqual(candidates[0]["transport"], "nvme")
        self.assertEqual(candidates[0]["partitions"][0]["path"], "/dev/nvme0n1p1")


class TestBootloader(unittest.TestCase):
    def test_limine_conf_with_windows_dual_boot_without_bogus_snapshot(self) -> None:
        entries = detect_esp_bootloaders(
            existing_paths=["EFI/Microsoft/Boot/bootmgfw.efi", "EFI/BOOT/BOOTX64.EFI"]
        )
        self.assertEqual(len(entries), 1)
        self.assertEqual(entries[0].name, "Windows Boot Manager")

        conf = generate_limine_conf(
            root_uuid="11111111-2222-3333-4444-555555555555",
            microcode_image="amd-ucode.img",
            kernel_params=("nvidia-drm.modeset=1",),
            other_entries=entries,
        )
        self.assertIn("/Veyra Linux", conf)
        self.assertIn("module_path: boot():/amd-ucode.img", conf)
        self.assertIn("module_path: boot():/initramfs-linux.img", conf)
        self.assertIn(
            "cmdline: root=UUID=11111111-2222-3333-4444-555555555555 rootflags=subvol=@ rw quiet loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0 nvidia-drm.modeset=1",
            conf,
        )
        self.assertNotIn("Rollback Template", conf)
        self.assertNotIn("/Veyra Linux (Snapshots)", conf)
        self.assertIn("/Windows Boot Manager", conf)
        self.assertIn("protocol: efi_chainload", conf)
        self.assertIn("image_path: boot():/EFI/Microsoft/Boot/bootmgfw.efi", conf)

    def test_uefi_full_disk_copies_fallback_and_bios_uses_bios_install(self) -> None:
        uefi_full = build_bootloader_config(
            root_uuid="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            efi_partition="/dev/nvme0n1p1",
            microcode_image="intel-ucode.img",
            existing_esp_paths=[],
            is_uefi=True,
            mode="full-disk",
            target_disk="/dev/nvme0n1",
        )
        joined_full = "\n".join(" ".join(cmd) for cmd in uefi_full.install_commands)
        self.assertIn("/mnt/boot/EFI/limine/BOOTX64.EFI", joined_full)
        self.assertIn("/mnt/boot/EFI/BOOT/BOOTX64.EFI", joined_full)
        self.assertIn("efibootmgr --create --disk /dev/nvme0n1 --part 1", joined_full)
        self.assertNotIn("Rollback Template", uefi_full.limine_conf)

        uefi_dual = build_bootloader_config(
            root_uuid="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            efi_partition="/dev/sda1",
            existing_esp_paths=[],
            is_uefi=True,
            mode="dual-boot",
        )
        joined_dual = "\n".join(" ".join(cmd) for cmd in uefi_dual.install_commands)
        self.assertNotIn("/mnt/boot/EFI/BOOT/BOOTX64.EFI", joined_dual)

        bios_cfg = build_bootloader_config(
            root_uuid="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            efi_partition="/dev/sda1",
            existing_esp_paths=[],
            is_uefi=False,
            mode="full-disk",
            target_disk="/dev/sda",
        )
        joined_bios = "\n".join(" ".join(cmd) for cmd in bios_cfg.install_commands)
        self.assertIn("limine-bios.sys", joined_bios)
        self.assertIn("limine bios-install /dev/sda", joined_bios)
        self.assertNotIn("efibootmgr", joined_bios)

        sync = generate_limine_snapper_sync_script(
            root_uuid="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            microcode_image="intel-ucode.img",
        )
        self.assertTrue(sync.startswith("#!/usr/bin/env bash\n"))
        self.assertIn("/boot/limine/limine.conf", sync)
        self.assertIn('if [[ -f "/boot/intel-ucode.img" ]]; then', sync)
        self.assertIn("subvol=@snapshots/%s/snapshot", sync)
        self.assertIn("limine-snapper-sync", uefi_full.pacman_hook)

    def test_limine_conf_guards_microcode_on_boot_partition_existence(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            boot_dir = Path(tmpdir) / "boot"
            boot_dir.mkdir(parents=True)

            missing_conf = generate_limine_conf(
                root_uuid="11111111-2222-3333-4444-555555555555",
                microcode_image="intel-ucode.img",
                boot_root=boot_dir,
            )
            self.assertNotIn("intel-ucode.img", missing_conf)
            self.assertIn("kernel_path: boot():/vmlinuz-linux", missing_conf)
            self.assertIn("module_path: boot():/initramfs-linux.img", missing_conf)
            self.assertIn("module_path: boot():/initramfs-linux-fallback.img", missing_conf)
            self.assertIn(
                "quiet loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0",
                missing_conf,
            )

            missing_cfg = build_bootloader_config(
                root_uuid="11111111-2222-3333-4444-555555555555",
                efi_partition="/dev/sda1",
                microcode_image="intel-ucode.img",
                existing_esp_paths=[],
                is_uefi=True,
                mode="full-disk",
                target_disk="/dev/sda",
                boot_root=boot_dir,
            )
            self.assertNotIn("intel-ucode.img", missing_cfg.limine_conf)
            self.assertNotIn("intel-ucode.img", missing_cfg.snapper_sync_script)

            (boot_dir / "intel-ucode.img").write_bytes(b"ucode")

            present_conf = generate_limine_conf(
                root_uuid="11111111-2222-3333-4444-555555555555",
                microcode_image="intel-ucode.img",
                boot_root=boot_dir,
            )
            self.assertEqual(present_conf.count("module_path: boot():/intel-ucode.img"), 2)

            present_cfg = build_bootloader_config(
                root_uuid="11111111-2222-3333-4444-555555555555",
                efi_partition="/dev/sda1",
                microcode_image="intel-ucode.img",
                existing_esp_paths=[],
                is_uefi=True,
                mode="full-disk",
                target_disk="/dev/sda",
                boot_root=boot_dir,
            )
            self.assertEqual(present_cfg.limine_conf.count("module_path: boot():/intel-ucode.img"), 2)
            self.assertIn('if [[ -f "/boot/intel-ucode.img" ]]; then', present_cfg.snapper_sync_script)


class TestInstallerHelpers(unittest.TestCase):
    def test_base_packages_includes_sudo(self) -> None:
        base_packages = load_base_packages(REPO_ROOT)
        self.assertIn("sudo", base_packages)

    def test_iso_packages_and_pacman_conf_support_offline_install(self) -> None:
        base_packages = load_base_packages(REPO_ROOT)
        iso_pkgs = [
            line.strip()
            for line in (REPO_ROOT / "iso" / "profile" / "packages.x86_64").read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]
        self.assertEqual(len(iso_pkgs), len(set(iso_pkgs)))
        self.assertIn("ffmpeg", base_packages)
        for pkg in (
            *base_packages,
            "squashfs-tools",
            "intel-ucode",
            "amd-ucode",
            *GPU_PACKAGES["amd"],
            *GPU_PACKAGES["intel"],
            *LAPTOP_PACKAGES,
        ):
            self.assertIn(pkg, iso_pkgs)
        self.assertNotIn("libva-mesa-driver", iso_pkgs)
        iso_pacman = (REPO_ROOT / "iso" / "profile" / "pacman.conf").read_text(encoding="utf-8")
        self.assertIn("ParallelDownloads = 10", iso_pacman)
        self.assertNotIn("DisableDownloadTimeout", iso_pacman)
        profiledef = (REPO_ROOT / "iso" / "profile" / "profiledef.sh").read_text(encoding="utf-8")
        self.assertIn("'-comp' 'zstd'", profiledef)
        self.assertNotIn("'-comp' 'xz'", profiledef)

    def test_find_live_squashfs_and_offline_helpers(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            bootmnt = Path(tmpdir) / "bootmnt"
            copytoram = Path(tmpdir) / "copytoram" / "airootfs.sfs"
            self.assertIsNone(_find_live_squashfs(bootmnt, copytoram_sfs=copytoram))

            fallback_sfs = bootmnt / "arch" / "x86_64" / "airootfs.sfs"
            fallback_sfs.parent.mkdir(parents=True)
            fallback_sfs.write_bytes(b"sfs")
            self.assertEqual(_find_live_squashfs(bootmnt, copytoram_sfs=copytoram), fallback_sfs)

            preferred_sfs = bootmnt / "veyra" / "x86_64" / "airootfs.sfs"
            preferred_sfs.parent.mkdir(parents=True)
            preferred_sfs.write_bytes(b"sfs")
            self.assertEqual(_find_live_squashfs(bootmnt, copytoram_sfs=copytoram), preferred_sfs)

            copytoram.parent.mkdir(parents=True)
            copytoram.write_bytes(b"ram-sfs")
            self.assertEqual(_find_live_squashfs(bootmnt, copytoram_sfs=copytoram), copytoram)

            (bootmnt / "veyra" / "boot").mkdir(parents=True)
            (bootmnt / "veyra" / "boot" / "intel-ucode.img").write_bytes(b"intel")
            (bootmnt / "veyra" / "boot" / "amd-ucode.img").write_bytes(b"amd")

            mount_root = Path(tmpdir) / "mnt"
            (mount_root / "etc" / "systemd" / "system" / "getty@tty1.service.d").mkdir(parents=True)
            (mount_root / "etc" / "systemd" / "system" / "getty@tty1.service.d" / "autologin.conf").write_text("x", encoding="utf-8")
            (mount_root / "etc" / "systemd" / "system" / "multi-user.target.wants").mkdir(parents=True)
            (mount_root / "etc" / "systemd" / "system" / "systemd-firstboot.service").write_text("x", encoding="utf-8")
            (mount_root / "etc" / "systemd" / "system" / "pacman-init.service").write_text("x", encoding="utf-8")
            (mount_root / "etc" / "systemd" / "system" / "multi-user.target.wants" / "pacman-init.service").write_text("x", encoding="utf-8")
            (mount_root / "etc" / "mkinitcpio.conf.d").mkdir(parents=True)
            (mount_root / "etc" / "mkinitcpio.conf.d" / "archiso.conf").write_text("x", encoding="utf-8")
            (mount_root / "root").mkdir(parents=True)
            (mount_root / "root" / ".bash_profile").write_text("x", encoding="utf-8")
            (mount_root / "etc" / "machine-id").write_text("liveid\n", encoding="utf-8")
            (mount_root / "etc" / "hostname").write_text("veyra-live\n", encoding="utf-8")

            _cleanup_live_iso_files(str(mount_root))
            self.assertFalse((mount_root / "etc" / "systemd" / "system" / "getty@tty1.service.d").exists())
            self.assertFalse((mount_root / "etc" / "systemd" / "system" / "systemd-firstboot.service").exists())
            self.assertFalse((mount_root / "etc" / "systemd" / "system" / "pacman-init.service").exists())
            self.assertFalse((mount_root / "etc" / "systemd" / "system" / "multi-user.target.wants" / "pacman-init.service").exists())
            self.assertFalse((mount_root / "etc" / "mkinitcpio.conf.d" / "archiso.conf").exists())
            self.assertFalse((mount_root / "root" / ".bash_profile").exists())
            self.assertFalse((mount_root / "etc" / "machine-id").exists())
            self.assertFalse((mount_root / "etc" / "hostname").exists())

            (mount_root / "usr" / "lib" / "modules" / "6.12.1-arch1-1").mkdir(parents=True)
            (mount_root / "usr" / "lib" / "modules" / "6.12.1-arch1-1" / "vmlinuz").write_bytes(b"kernel")
            _ensure_target_kernel_and_ucode(str(mount_root), preferred_sfs)
            self.assertEqual((mount_root / "boot" / "vmlinuz-linux").read_bytes(), b"kernel")
            self.assertEqual((mount_root / "boot" / "intel-ucode.img").read_bytes(), b"intel")
            self.assertEqual((mount_root / "boot" / "amd-ucode.img").read_bytes(), b"amd")
            self.assertTrue((mount_root / "etc" / "mkinitcpio.d" / "linux.preset").is_file())

            host_gnupg = Path(tmpdir) / "host_gnupg"
            host_gnupg.mkdir()
            (host_gnupg / "pubring.gpg").write_bytes(b"pubring")
            (host_gnupg / "S.gpg-agent").write_bytes(b"sock")
            copied = _copy_host_pacman_keyring(str(mount_root), host_gnupg_dir=host_gnupg)
            self.assertTrue(copied)
            self.assertEqual((mount_root / "etc" / "pacman.d" / "gnupg" / "pubring.gpg").read_bytes(), b"pubring")
            self.assertFalse((mount_root / "etc" / "pacman.d" / "gnupg" / "S.gpg-agent").exists())

    def test_strip_fstab_subvolid(self) -> None:
        raw = (
            "UUID=1234 / btrfs rw,noatime,compress=zstd:1,subvolid=256,subvol=/@ 0 0\n"
            "UUID=1234 /home btrfs rw,noatime,subvol=/@home,subvolid=257 0 0\n"
        )
        cleaned = strip_fstab_subvolid(raw)
        self.assertNotIn("subvolid=", cleaned)
        self.assertIn("compress=zstd:1,subvol=/@", cleaned)
        self.assertIn("subvol=/@home 0 0", cleaned)

    def test_enable_locale_in_gen(self) -> None:
        text = "#de_DE.UTF-8 UTF-8\n#en_US.UTF-8 UTF-8\n"
        updated = enable_locale_in_gen(text, "en_US.UTF-8")
        self.assertIn("\nen_US.UTF-8 UTF-8\n", updated)
        self.assertIn("#de_DE.UTF-8 UTF-8", updated)
        added = enable_locale_in_gen("#de_DE.UTF-8 UTF-8\n", "fr_FR.UTF-8")
        self.assertIn("fr_FR.UTF-8 UTF-8\n", added)

    def test_enable_multilib_in_pacman_conf(self) -> None:
        conf = "[extra]\nInclude = /etc/pacman.d/mirrorlist\n\n#[multilib]\n#Include = /etc/pacman.d/mirrorlist\n"
        updated = enable_multilib_in_pacman_conf(conf)
        self.assertIn("\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n", updated)

    def test_set_pacman_parallel_downloads(self) -> None:
        conf = "[options]\n#ParallelDownloads = 5\nColor\n"
        updated = set_pacman_parallel_downloads(conf, 10)
        self.assertIn("ParallelDownloads = 10\n", updated)
        self.assertNotIn("#ParallelDownloads", updated)

        no_key = "[options]\nColor\n"
        inserted = set_pacman_parallel_downloads(no_key, 10)
        self.assertIn("[options]\nParallelDownloads = 10\nColor\n", inserted)

    def test_configure_mkinitcpio_fast_compression(self) -> None:
        text = 'MODULES=()\n#COMPRESSION="zstd"\n#COMPRESSION_OPTIONS=()\n'
        updated = configure_mkinitcpio_fast_compression(text)
        self.assertIn('COMPRESSION="zstd"\n', updated)
        self.assertIn("COMPRESSION_OPTIONS=(-T0 --fast)\n", updated)
        self.assertNotIn('#COMPRESSION="zstd"', updated)

    def test_add_mkinitcpio_modules(self) -> None:
        text = "MODULES=(btrfs)\nHOOKS=(base udev autodetect)\n"
        updated = add_mkinitcpio_modules(text, NVIDIA_KMS_MODULES)
        self.assertIn("MODULES=(btrfs nvidia nvidia_modeset nvidia_uvm nvidia_drm)", updated)

    def test_build_pacstrap_pacman_conf(self) -> None:
        base = "[options]\nArchitecture = auto\n#ParallelDownloads = 5\n#[multilib]\n#Include = /etc/pacman.d/mirrorlist\n"
        conf = build_pacstrap_pacman_conf(base, Path("/opt/veyra/repo"))
        self.assertIn("ParallelDownloads = 10", conf)
        self.assertNotIn("DisableDownloadTimeout", conf)
        self.assertIn("\n[multilib]\nInclude = /etc/pacman.d/mirrorlist", conf)
        self.assertIn("[veyra-local]", conf)
        self.assertIn("Server = file:///opt/veyra/repo", conf)

        without_repo = build_pacstrap_pacman_conf(base, None)
        self.assertIn("ParallelDownloads = 10", without_repo)
        self.assertNotIn("DisableDownloadTimeout", without_repo)
        self.assertNotIn("[veyra-local]", without_repo)

    def test_offline_install_skips_missing_hw_when_offline(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            mount_root = Path(tmpdir) / "mnt"
            mount_root.mkdir()
            sfs_path = Path(tmpdir) / "airootfs.sfs"
            sfs_path.write_bytes(b"sfs")
            hw = detect_hardware(
                cpuinfo_text="vendor_id : AuthenticAMD\n",
                lspci_text="01:00.0 3D controller: NVIDIA GeForce RTX 4060\n",
                power_supply_entries=[],
                backlight_entries=[],
                is_uefi=True,
            )
            events: list[dict[str, object]] = []
            with (
                mock.patch("installer.offline._run_unsquashfs_with_progress"),
                mock.patch("installer.offline._cleanup_live_iso_files"),
                mock.patch("installer.offline._ensure_target_kernel_and_ucode"),
                mock.patch("installer.offline._configure_target_pacman_conf"),
                mock.patch("installer.offline._copy_host_pacman_keyring", return_value=True),
                mock.patch("installer.offline._missing_pacman_packages", return_value=["linux-headers", "nvidia-dkms"]),
                mock.patch("installer.offline._is_network_reachable", return_value=False),
                mock.patch("installer.offline._run_pacman_with_retry") as pacman_mock,
            ):
                _install_base_system_offline(str(mount_root), sfs_path, hw, progress_cb=events.append)

            pacman_mock.assert_not_called()
            self.assertTrue(
                any(
                    e.get("type") == "log" and "Offline install detected; skipping online hardware packages" in str(e.get("line", ""))
                    for e in events
                )
            )

    def test_offline_install_syncs_linux_with_nvidia_dkms_and_handles_failure(self) -> None:
        self.assertEqual(
            _prepare_hardware_install_packages(["linux-headers", "nvidia-dkms", "nvidia-utils"]),
            ["linux", "linux-headers", "nvidia-dkms", "nvidia-utils"],
        )
        self.assertEqual(
            _prepare_hardware_install_packages(["mesa", "vulkan-radeon"]),
            ["mesa", "vulkan-radeon"],
        )
        with tempfile.TemporaryDirectory() as tmpdir:
            mount_root = Path(tmpdir) / "mnt"
            (mount_root / "etc" / "pacman.d" / "gnupg").mkdir(parents=True)
            (mount_root / "etc" / "pacman.d" / "gnupg" / "pubring.gpg").write_bytes(b"pub")
            sfs_path = Path(tmpdir) / "airootfs.sfs"
            sfs_path.write_bytes(b"sfs")
            hw = detect_hardware(
                cpuinfo_text="vendor_id : AuthenticAMD\n",
                lspci_text="01:00.0 3D controller: NVIDIA GeForce RTX 4060\n",
                power_supply_entries=[],
                backlight_entries=[],
                is_uefi=True,
            )
            events: list[dict[str, object]] = []
            with (
                mock.patch("installer.offline._run_unsquashfs_with_progress"),
                mock.patch("installer.offline._cleanup_live_iso_files"),
                mock.patch("installer.offline._ensure_target_kernel_and_ucode"),
                mock.patch("installer.offline._configure_target_pacman_conf"),
                mock.patch("installer.offline._copy_host_pacman_keyring", return_value=True),
                mock.patch(
                    "installer.offline._missing_pacman_packages",
                    return_value=["linux-headers", "nvidia-dkms", "nvidia-utils", "egl-wayland"],
                ),
                mock.patch("installer.offline._is_network_reachable", return_value=True),
                mock.patch("installer.offline._ensure_mirrorlist"),
                mock.patch(
                    "installer.offline._run_pacman_with_retry",
                    side_effect=RuntimeError("pacman timed out after 600s"),
                ) as pacman_mock,
            ):
                _install_base_system_offline(str(mount_root), sfs_path, hw, progress_cb=events.append)

            pacman_mock.assert_called_once_with(
                str(mount_root),
                ["linux", "linux-headers", "nvidia-dkms", "nvidia-utils", "egl-wayland"],
                progress_cb=events.append,
                timeout=HARDWARE_PACMAN_TIMEOUT_SECONDS,
            )
            self.assertTrue(any(e.get("type") == "warn" and "timed out" in str(e.get("message", "")) for e in events))

    def test_offline_install_reinstalls_missing_ucode_when_online(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            mount_root = Path(tmpdir) / "mnt"
            (mount_root / "etc" / "pacman.d" / "gnupg").mkdir(parents=True)
            (mount_root / "etc" / "pacman.d" / "gnupg" / "pubring.gpg").write_bytes(b"pub")
            (mount_root / "boot").mkdir(parents=True)
            sfs_path = Path(tmpdir) / "airootfs.sfs"
            sfs_path.write_bytes(b"sfs")
            hw = detect_hardware(
                cpuinfo_text="vendor_id : GenuineIntel\n",
                lspci_text="00:02.0 VGA compatible controller: Intel UHD\n",
                power_supply_entries=[],
                backlight_entries=[],
                is_uefi=True,
            )
            events: list[dict[str, object]] = []
            with (
                mock.patch("installer.offline._run_unsquashfs_with_progress"),
                mock.patch("installer.offline._cleanup_live_iso_files"),
                mock.patch("installer.offline._ensure_target_kernel_and_ucode"),
                mock.patch("installer.offline._configure_target_pacman_conf"),
                mock.patch("installer.offline._copy_host_pacman_keyring", return_value=True),
                mock.patch("installer.offline._missing_pacman_packages", return_value=[]),
                mock.patch("installer.offline._is_network_reachable", return_value=True),
                mock.patch("installer.offline._ensure_mirrorlist"),
                mock.patch("installer.offline._run_pacman_with_retry") as pacman_mock,
            ):
                _install_base_system_offline(str(mount_root), sfs_path, hw, progress_cb=events.append)

            pacman_mock.assert_called_once_with(
                str(mount_root),
                ["intel-ucode"],
                progress_cb=events.append,
                timeout=HARDWARE_PACMAN_TIMEOUT_SECONDS,
                needed=False,
            )

    def test_unpack_progress_calculation_and_monitor(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            sfs_path = Path(tmpdir) / "airootfs.sfs"
            sfs_path.write_bytes(b"x" * 1000)
            zstd_sb = "Compression zstd\nFilesystem size 1000.00 Kbytes (0.98 Mbytes)\n"
            xz_sb = "Compression xz\nFilesystem size 1000.00 Kbytes (0.98 Mbytes)\n"
            self.assertEqual(_estimate_unpacked_bytes(sfs_path, superblock_text=zstd_sb), 1000 * 1024 * 3)
            self.assertEqual(_estimate_unpacked_bytes(sfs_path, superblock_text=xz_sb), int(1000 * 1024 * 3.6))
            self.assertEqual(_estimate_unpacked_bytes(sfs_path, superblock_text=""), 3000)

            self.assertEqual(_compute_unpack_progress(0, 1000), (0, UNPACK_PROGRESS_START))
            self.assertEqual(_compute_unpack_progress(500, 1000), (50, 21))
            self.assertEqual(_compute_unpack_progress(2000, 1000), (99, 23))

            used_readings = iter([1000, 1500, 1900, 1900])
            events: list[dict[str, object]] = []

            def fake_run_logged(cmd: list[str], progress_cb: object = None, **kwargs: object) -> None:
                import time
                time.sleep(0.06)

            with (
                mock.patch("installer.offline._get_mount_used_bytes", side_effect=lambda _: next(used_readings, 1900)),
                mock.patch("installer.offline._estimate_unpacked_bytes", return_value=1000),
                mock.patch("installer.offline._run_logged", side_effect=fake_run_logged),
            ):
                _run_unsquashfs_with_progress(tmpdir, sfs_path, progress_cb=events.append, poll_interval=0.01)

            progress_percents = [int(e["percent"]) for e in events if e.get("type") == "progress"]
            self.assertTrue(progress_percents)
            self.assertEqual(progress_percents[-1], UNPACK_PROGRESS_END)
            self.assertEqual(progress_percents, sorted(progress_percents))
            self.assertTrue(all(UNPACK_PROGRESS_START <= p <= UNPACK_PROGRESS_END for p in progress_percents))
            self.assertTrue(any(e.get("type") == "log" and "Unpacking system image... 100%" in str(e.get("line", "")) for e in events))

    def test_set_chroot_passwords_uses_stdin_not_argv(self) -> None:
        with mock.patch("installer.chroot.subprocess.run") as run_mock:
            set_chroot_passwords("/mnt", "alex", "s3cr3t!")
        run_mock.assert_called_once()
        args, kwargs = run_mock.call_args
        self.assertEqual(args[0], ["arch-chroot", "/mnt", "chpasswd"])
        self.assertNotIn("s3cr3t!", " ".join(args[0]))
        self.assertEqual(kwargs.get("input"), "alex:s3cr3t!\nroot:s3cr3t!\n")
        self.assertTrue(kwargs.get("text"))
        self.assertTrue(kwargs.get("check"))

    def test_network_probe_and_wifi_scan_parsing(self) -> None:
        net = probe_network("wifi:connected:Home\\:5G\nethernet:disconnected:\n")
        self.assertEqual(net, {"online": True, "type": "wifi", "active_name": "Home:5G"})
        scan = scan_wifi(
            "Office\\:Net:70:WPA2:no\n"
            "Office\\:Net:85:WPA2:no\n"
            "Home\\:5G:62:WPA2 WPA3:yes\n"
            ":40:WPA2:no\n"
        )
        self.assertEqual(len(scan["networks"]), 2)
        self.assertEqual(scan["networks"][0]["ssid"], "Home:5G")
        self.assertTrue(scan["networks"][0]["active"])
        self.assertEqual(scan["networks"][1]["ssid"], "Office:Net")
        self.assertEqual(scan["networks"][1]["signal"], 85)

    def test_ensure_mirrorlist_writes_geoip_mirrors_when_missing_or_commented(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            mirrorlist = Path(tmpdir) / "etc" / "pacman.d" / "mirrorlist"
            events: list[dict[str, object]] = []
            wrote_missing = _ensure_mirrorlist(mirrorlist_path=mirrorlist, progress_cb=events.append)
            self.assertTrue(wrote_missing)
            content = mirrorlist.read_text(encoding="utf-8")
            for mirror in DEFAULT_MIRRORS:
                self.assertIn(mirror, content)
            self.assertTrue(any(e.get("type") == "log" for e in events))

            mirrorlist.write_text("#Server = https://example.org/$repo/os/$arch\n\n", encoding="utf-8")
            wrote_commented = _ensure_mirrorlist(mirrorlist_path=mirrorlist)
            self.assertTrue(wrote_commented)
            self.assertIn(DEFAULT_MIRRORS[0], mirrorlist.read_text(encoding="utf-8"))

            custom = "Server = https://custom.example.org/$repo/os/$arch\n"
            mirrorlist.write_text(custom, encoding="utf-8")
            wrote_active = _ensure_mirrorlist(mirrorlist_path=mirrorlist)
            self.assertFalse(wrote_active)
            self.assertEqual(mirrorlist.read_text(encoding="utf-8"), custom)

    def test_ensure_pacman_keyring_initializes_when_missing_and_skips_when_present(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            pubring = Path(tmpdir) / "gnupg" / "pubring.gpg"
            called: list[list[str]] = []
            events: list[dict[str, object]] = []

            def fake_run_logged(cmd: list[str], progress_cb=None) -> None:
                called.append(list(cmd))
                if progress_cb is not None:
                    progress_cb({"type": "log", "line": f"ran {cmd[0]}"})

            initialized = _ensure_pacman_keyring(progress_cb=events.append, pubring_path=pubring, run_fn=fake_run_logged)
            self.assertTrue(initialized)
            self.assertEqual(
                called,
                [
                    ["pacman-key", "--init"],
                    ["pacman-key", "--populate", "archlinux"],
                ],
            )
            self.assertTrue(any(e.get("type") == "log" for e in events))

            pubring.parent.mkdir(parents=True, exist_ok=True)
            pubring.write_bytes(b"pubring")
            called.clear()
            skipped = _ensure_pacman_keyring(pubring_path=pubring, run_fn=fake_run_logged)
            self.assertFalse(skipped)
            self.assertEqual(called, [])

    def test_agents_directory_staged_in_iso_and_copied_by_installer(self) -> None:
        self.assertTrue((REPO_ROOT / "agents" / "AGENTS.md").is_file())
        build_sh = (REPO_ROOT / "iso" / "build.sh").read_text(encoding="utf-8")
        self.assertIn('"agents"', build_sh)
        self.assertIn('"agents/AGENTS.md"', build_sh)
        self.assertIn("pacman-init.service", build_sh)
        self.assertIn("airootfs/etc/pacman.d/mirrorlist", build_sh)
        self.assertTrue((REPO_ROOT / "iso" / "profile" / "airootfs" / "etc" / "pacman.d" / "mirrorlist").is_file())
        self.assertTrue(
            (REPO_ROOT / "iso" / "profile" / "airootfs" / "etc" / "systemd" / "system" / "pacman-init.service").is_file()
        )
        plan = build_install_plan(
            config={
                "mode": "full-disk",
                "target_disk": "/dev/nvme0n1",
                "mount_root": "/mnt",
            },
            repo_root=REPO_ROOT,
            dry_run=True,
        )
        self.assertIn(["cp", "-a", f"{REPO_ROOT}/.", "/mnt/opt/veyra/"], plan["chroot_commands"])

    def test_cleanup_mount_kills_gpg_agent_syncs_and_retries_umount(self) -> None:
        calls: list[list[str]] = []
        umount_attempts = 0

        def fake_run(cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
            nonlocal umount_attempts
            calls.append(list(cmd))
            if cmd and cmd[0] == "umount":
                umount_attempts += 1
                rc = 32 if umount_attempts == 1 else 0
                return subprocess.CompletedProcess(cmd, rc, stdout="", stderr="")
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

        with (
            mock.patch("installer.chroot.subprocess.run", side_effect=fake_run),
            mock.patch("installer.chroot.time.sleep") as sleep_mock,
        ):
            _cleanup_mount("/mnt")

        self.assertEqual(
            calls,
            [
                ["gpgconf", "--homedir", "/mnt/etc/pacman.d/gnupg", "--kill", "gpg-agent"],
                ["sync"],
                ["umount", "-R", "/mnt"],
                ["umount", "-R", "/mnt"],
            ],
        )
        sleep_mock.assert_called_once_with(1)

    def test_run_logged_streams_lines_and_formats_concise_error(self) -> None:
        events: list[dict[str, object]] = []
        fake_stdout = io.StringIO("downloading core.db\n\nerror: no servers configured for repository\nfinishing up\n")
        fake_proc = mock.MagicMock()
        fake_proc.stdout = fake_stdout
        fake_proc.wait.return_value = 1

        long_cmd = ["pacstrap", "-K", "/mnt", *(f"pkg-{i}" for i in range(56))]
        with mock.patch("installer.runner.subprocess.Popen", return_value=fake_proc) as popen_mock:
            with self.assertRaises(RuntimeError) as ctx:
                _run_logged(long_cmd, progress_cb=events.append)
        self.assertEqual(popen_mock.call_args.kwargs.get("stdin"), subprocess.DEVNULL)

        msg = str(ctx.exception)
        self.assertEqual(msg, "pacstrap failed (exit 1): error: no servers configured for repository")
        self.assertLessEqual(len(msg), 200)
        self.assertNotIn("pkg-55", msg)
        self.assertEqual(
            events,
            [
                {"type": "log", "line": "downloading core.db"},
                {"type": "log", "line": "error: no servers configured for repository"},
                {"type": "log", "line": "finishing up"},
            ],
        )

        long_line = "ERROR: " + ("x" * 260)
        fake_proc_long = mock.MagicMock()
        fake_proc_long.stdout = io.StringIO(long_line + "\n")
        fake_proc_long.wait.return_value = 2
        with mock.patch("installer.runner.subprocess.Popen", return_value=fake_proc_long):
            with self.assertRaises(RuntimeError) as ctx_long:
                _run_logged(["arch-chroot", "/mnt", "mkinitcpio", "-P"])
        self.assertLessEqual(len(str(ctx_long.exception)), 200)
        self.assertTrue(str(ctx_long.exception).startswith("arch-chroot failed (exit 2): "))
        self.assertTrue(str(ctx_long.exception).endswith("..."))

    def test_run_logged_enforces_timeout(self) -> None:
        with self.assertRaises(RuntimeError) as ctx:
            _run_logged([sys.executable, "-c", "import time; time.sleep(5)"], timeout=0.2)
        self.assertIn("timed out", str(ctx.exception))


class TestInstallerEndToEnd(unittest.TestCase):
    def test_dry_run_with_config_file(self) -> None:
        config_payload = {
            "mode": "dual-boot",
            "efi_partition": "/dev/nvme0n1p1",
            "root_partition": "/dev/nvme0n1p5",
            "hostname": "veyra-box",
            "username": "sam",
            "password": "hidden-password",
            "timezone": "UTC",
            "locale": "en_US.UTF-8",
            "keymap": "us",
            "apps": ["helix", "firefox", "magpie"],
            "root_uuid": "99999999-8888-7777-6666-555555555555",
            "esp_paths": ["EFI/Microsoft/Boot/bootmgfw.efi"],
            "hardware_probe": {
                "cpuinfo": "vendor_id : AuthenticAMD\n",
                "lspci": (
                    "01:00.0 3D controller: NVIDIA Corporation RTX 4060\n"
                    "05:00.0 VGA compatible controller: AMD Radeon 780M\n"
                ),
                "power_supply": ["BAT0"],
                "backlight": ["amdgpu_bl0"],
                "is_uefi": True,
            },
        }
        installer_script = REPO_ROOT / "installer" / "veyra_install.py"
        base_packages = load_base_packages(REPO_ROOT)

        with tempfile.TemporaryDirectory() as tmpdir:
            config_path = Path(tmpdir) / "plan.json"
            config_path.write_text(json.dumps(config_payload), encoding="utf-8")

            text_proc = subprocess.run(
                [sys.executable, str(installer_script), "--dry-run", "--config", str(config_path)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(text_proc.returncode, 0, msg=text_proc.stderr)
            self.assertIn("Veyra Install Plan", text_proc.stdout)
            self.assertIn("Windows Boot Manager", text_proc.stdout)
            self.assertIn("magpie (unavailable placeholder)", text_proc.stdout)
            self.assertNotIn("hidden-password", text_proc.stdout)

            json_proc = subprocess.run(
                [
                    sys.executable,
                    str(installer_script),
                    "--dry-run",
                    "--json",
                    "--config",
                    str(config_path),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(json_proc.returncode, 0, msg=json_proc.stderr)
            self.assertNotIn("hidden-password", json_proc.stdout)
            plan = json.loads(json_proc.stdout)

        for pkg in base_packages:
            self.assertIn(pkg, plan["pacstrap_packages"])
        for hw_pkg in ("amd-ucode", "linux-headers", "nvidia-dkms", "vulkan-radeon", "brightnessctl"):
            self.assertIn(hw_pkg, plan["pacstrap_packages"])

        selected_ids = [app["id"] for app in plan["selected_apps"]]
        self.assertEqual(selected_ids, ["helix", "firefox"])
        for pkg in ("sway","wayvnc","tigervnc"):
            self.assertNotIn(pkg,plan["pacstrap_packages"])
        config_payload["apps"] = ["agent-spaces"]
        optional = build_install_plan(config=config_payload, repo_root=REPO_ROOT, dry_run=True)
        for pkg in ("sway","wayvnc","tigervnc","grim","wtype","wl-clipboard","xwayland-satellite"):
            self.assertEqual(optional["pacstrap_packages"].count(pkg),1)
        self.assertEqual(
            plan["skipped_apps"],
            [{"id": "magpie", "reason": "unavailable placeholder"}],
        )

        self.assertFalse(plan["disk"]["format_efi"])
        self.assertIn("/mnt/etc/snapper/configs/root", plan["files_to_write"])
        self.assertIn("/mnt/etc/snapper/configs/home", plan["files_to_write"])
        self.assertEqual(
            plan["files_to_write"]["/mnt/etc/conf.d/snapper"],
            'SNAPPER_CONFIGS="root home"\n',
        )
        self.assertIn("/mnt/boot/limine/limine.conf", plan["files_to_write"])
        self.assertIn("/mnt/etc/greetd/config.toml", plan["files_to_write"])
        self.assertIn("/mnt/etc/greetd/niri.kdl", plan["files_to_write"])
        self.assertIn("/mnt/etc/pam.d/greetd", plan["files_to_write"])
        self.assertIn("/mnt/etc/systemd/system/greetd.service.d/quiet.conf", plan["files_to_write"])
        self.assertIn(
            "niri -c /etc/greetd/niri.kdl -- quickshell -p /opt/veyra/shell/Greeter.qml",
            plan["files_to_write"]["/mnt/etc/greetd/config.toml"],
        )
        self.assertIn("skip-at-startup", plan["files_to_write"]["/mnt/etc/greetd/niri.kdl"])
        self.assertIn("#09090b", plan["files_to_write"]["/mnt/etc/greetd/niri.kdl"])
        greetd_pam = plan["files_to_write"]["/mnt/etc/pam.d/greetd"]
        self.assertIn("auth       include      system-local-login", greetd_pam)
        self.assertIn("auth       optional     pam_gnome_keyring.so", greetd_pam)
        self.assertIn("account    include      system-local-login", greetd_pam)
        self.assertIn("password   include      system-local-login", greetd_pam)
        self.assertIn("session    include      system-local-login", greetd_pam)
        self.assertIn("session    optional     pam_gnome_keyring.so auto_start", greetd_pam)
        quiet_dropin = plan["files_to_write"]["/mnt/etc/systemd/system/greetd.service.d/quiet.conf"]
        self.assertIn("Conflicts=getty@tty1.service", quiet_dropin)
        self.assertIn("StandardOutput=null", quiet_dropin)
        self.assertIn("StandardError=journal", quiet_dropin)
        self.assertIn("TTYReset=no", quiet_dropin)
        self.assertIn("TTYVHangup=no", quiet_dropin)
        self.assertIn("TTYVTDisallocate=no", quiet_dropin)
        self.assertIn("Windows Boot Manager", plan["bootloader"]["limine_conf"])
        self.assertIn("rootflags=subvol=@ rw", plan["bootloader"]["limine_conf"])
        self.assertNotIn("Rollback Template", plan["bootloader"]["limine_conf"])

    def test_probe_json_and_apply_config_dry_run_progress(self) -> None:
        installer_script = REPO_ROOT / "installer" / "veyra_install.py"
        probe_proc = subprocess.run(
            [sys.executable, str(installer_script), "--probe-json"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(probe_proc.returncode, 0, msg=probe_proc.stderr)
        probe = json.loads(probe_proc.stdout)
        for key in ("hardware", "disks", "network", "timezones", "keymaps", "apps"):
            self.assertIn(key, probe)
        self.assertIn("is_uefi", probe["hardware"])
        self.assertIn("UTC", probe["timezones"])
        self.assertIn("us", probe["keymaps"])
        self.assertTrue(any(app["id"] == "claude-code" and app["source"] == "npm" for app in probe["apps"]))
        self.assertTrue(any(app["id"] == "agy" and app["source"] == "script" for app in probe["apps"]))

        cfg = {
            "mode": "full-disk",
            "disk": "/dev/nvme0n1",
            "hostname": "veyra-test",
            "username": "casey",
            "password": "pw",
            "timezone": "UTC",
            "locale": "en_US.UTF-8",
            "keymap": "us",
            "apps": ["helix"],
        }
        with tempfile.TemporaryDirectory() as tmpdir:
            cfg_path = Path(tmpdir) / "apply.json"
            cfg_path.write_text(json.dumps(cfg), encoding="utf-8")
            proc = subprocess.run(
                [
                    sys.executable,
                    str(installer_script),
                    "--apply-config",
                    str(cfg_path),
                    "--dry-run",
                    "--json-progress",
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            events = [json.loads(line) for line in proc.stdout.splitlines() if line.strip()]
            step_running = [e for e in events if e["type"] == "step" and e["status"] == "running"]
            step_done = [e for e in events if e["type"] == "step" and e["status"] == "done"]
            self.assertEqual(len(step_running), 8)
            self.assertEqual(len(step_done), 8)
            self.assertEqual(events[-1]["type"], "done")

    def test_execute_install_defers_uuid_esp_and_cleans_up(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            mount_root = Path(tmpdir) / "mnt"
            (mount_root / "boot" / "EFI" / "Microsoft" / "Boot").mkdir(parents=True)
            (mount_root / "boot" / "EFI" / "Microsoft" / "Boot" / "bootmgfw.efi").write_bytes(b"efi")
            (mount_root / "etc").mkdir(parents=True)
            (mount_root / "etc" / "locale.gen").write_text("#en_US.UTF-8 UTF-8\n", encoding="utf-8")
            (mount_root / "etc" / "mkinitcpio.conf").write_text("MODULES=()\n", encoding="utf-8")
            (mount_root / "etc" / "pacman.conf").write_text(
                "#[multilib]\n#Include = /etc/pacman.d/mirrorlist\n",
                encoding="utf-8",
            )
            (mount_root / "usr" / "bin").mkdir(parents=True)
            (mount_root / "usr" / "bin" / "yay").write_text("#!/bin/sh\n", encoding="utf-8")

            local_repo = Path(tmpdir) / "repo"
            local_repo.mkdir()
            (local_repo / "veyra-local.db.tar.gz").write_bytes(b"db")

            config = {
                "mode": "dual-boot",
                "efi_partition": "/dev/nvme0n1p1",
                "root_partition": "/dev/nvme0n1p5",
                "mount_root": str(mount_root),
                "hostname": "veyra-hw",
                "username": "jordan",
                "password": "top-secret-password",
                "timezone": "UTC",
                "locale": "en_US.UTF-8",
                "keymap": "us",
                "apps": ["helix", "claude-code", "agy", "vscode"],
                "hardware_probe": {
                    "cpuinfo": "vendor_id : AuthenticAMD\n",
                    "lspci": "01:00.0 VGA compatible controller: NVIDIA Corporation RTX 4070\n",
                    "power_supply": [],
                    "backlight": [],
                    "is_uefi": True,
                },
            }

            plan = build_install_plan(
                config=config,
                repo_root=REPO_ROOT,
                dry_run=False,
                local_repo_dir=local_repo,
            )
            self.assertIn("yay-bin", plan["pacstrap_packages"])
            self.assertIn("helix", plan["pacstrap_packages"])
            self.assertIn("nodejs", plan["pacstrap_packages"])
            self.assertIn("npm", plan["pacstrap_packages"])

            recorded: list[tuple[list[str], dict[str, object]]] = []
            events: list[dict[str, object]] = []

            def fake_run(cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
                recorded.append((list(cmd), dict(kwargs)))
                if cmd and cmd[0] == "blkid":
                    return subprocess.CompletedProcess(cmd, 0, stdout="12345678-aaaa-bbbb-cccc-1234567890ab\n", stderr="")
                if cmd and cmd[0] == "genfstab":
                    return subprocess.CompletedProcess(
                        cmd,
                        0,
                        stdout="UUID=12345678-aaaa-bbbb-cccc-1234567890ab / btrfs rw,subvolid=256,subvol=/@ 0 0\n",
                        stderr="",
                    )
                return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

            def fake_popen(cmd: list[str], **kwargs: object) -> mock.MagicMock:
                recorded.append((list(cmd), dict(kwargs)))
                proc = mock.MagicMock()
                if "yay -S" in " ".join(cmd):
                    proc.stdout = io.StringIO("error: aur timeout\n")
                    proc.wait.return_value = 1
                else:
                    proc.stdout = io.StringIO(f"ok {cmd[0]}\n")
                    proc.wait.return_value = 0
                return proc

            with (
                mock.patch("installer.veyra_install._run_preflight_checks"),
                mock.patch("installer.veyra_install._find_live_squashfs", return_value=None),
                mock.patch("installer.veyra_install._ensure_mirrorlist") as mirror_mock,
                mock.patch("installer.veyra_install._ensure_pacman_keyring") as keyring_mock,
                mock.patch("installer.chroot.subprocess.run", side_effect=fake_run),
                mock.patch("installer.runner.subprocess.Popen", side_effect=fake_popen),
            ):
                execute_install_plan(plan, dry_run=False, progress_cb=events.append)

            mirror_mock.assert_called_once()
            keyring_mock.assert_called_once()

            cmds = [c for c, _ in recorded]
            mkfs_idx = next(i for i, c in enumerate(cmds) if c[0] == "mkfs.btrfs")
            blkid_idx = next(i for i, c in enumerate(cmds) if c[0] == "blkid")
            self.assertLess(mkfs_idx, blkid_idx)

            limine_conf = (mount_root / "boot" / "limine" / "limine.conf").read_text(encoding="utf-8")
            self.assertIn("12345678-aaaa-bbbb-cccc-1234567890ab", limine_conf)
            self.assertIn("/Windows Boot Manager", limine_conf)

            fstab_text = (mount_root / "etc" / "fstab").read_text(encoding="utf-8")
            self.assertNotIn("subvolid=", fstab_text)

            locale_gen = (mount_root / "etc" / "locale.gen").read_text(encoding="utf-8")
            self.assertIn("en_US.UTF-8 UTF-8", locale_gen)

            mkinitcpio = (mount_root / "etc" / "mkinitcpio.conf").read_text(encoding="utf-8")
            self.assertIn("nvidia_drm", mkinitcpio)
            self.assertIn('COMPRESSION="zstd"', mkinitcpio)
            self.assertIn("COMPRESSION_OPTIONS=(-T0 --fast)", mkinitcpio)

            pacman_conf = (mount_root / "etc" / "pacman.conf").read_text(encoding="utf-8")
            self.assertIn("[multilib]", pacman_conf)
            self.assertIn("ParallelDownloads = 10", pacman_conf)
            self.assertNotIn("DisableDownloadTimeout", pacman_conf)
            self.assertTrue(
                any(
                    e.get("type") == "log" and "No live squashfs image found; falling back to online pacstrap" in str(e.get("line", ""))
                    for e in events
                )
            )

            npm_calls = [c for c in cmds if len(c) >= 3 and c[2] == "npm"]
            self.assertEqual(len(npm_calls), 1)
            self.assertIn("--no-audit", npm_calls[0])
            self.assertIn("--no-fund", npm_calls[0])
            self.assertIn("@anthropic-ai/claude-code", npm_calls[0])

            script_calls = [c for c in cmds if "antigravity.google/cli/install.sh" in " ".join(c)]
            self.assertEqual(len(script_calls), 1)
            self.assertEqual(script_calls[0][:7], ["arch-chroot", str(mount_root), "su", "-s", "/bin/sh", "-", "jordan"])

            yay_calls = [c for c in cmds if "yay -S" in " ".join(c)]
            self.assertEqual(len(yay_calls), 1)
            self.assertIn("--answerdiff None", " ".join(yay_calls[0]))
            self.assertIn("--removemake", " ".join(yay_calls[0]))
            self.assertIn("PKGEXT='.pkg.tar'", " ".join(yay_calls[0]))
            self.assertIn("/bin/sh", yay_calls[0])

            pacstrap_calls = [c for c in cmds if c[0] == "pacstrap"]
            self.assertEqual(len(pacstrap_calls), 1)
            self.assertIn("-C", pacstrap_calls[0])

            hwclock_calls = [(c, kw) for c, kw in recorded if len(c) >= 4 and c[2] == "hwclock"]
            self.assertEqual(len(hwclock_calls), 1)
            self.assertFalse(hwclock_calls[0][1].get("check", True))

            chpasswd_calls = [(c, kw) for c, kw in recorded if len(c) >= 3 and c[2] == "chpasswd"]
            self.assertEqual(len(chpasswd_calls), 1)
            self.assertEqual(chpasswd_calls[0][1].get("input"), "jordan:top-secret-password\nroot:top-secret-password\n")

            self.assertFalse((mount_root / "etc" / "sudoers.d" / "99-veyra-install-nopasswd").exists())
            self.assertTrue(any(e.get("type") == "warn" for e in events))
            self.assertEqual(events[-1].get("type"), "done")
            self.assertEqual(
                cmds[-3:],
                [
                    ["gpgconf", "--homedir", f"{mount_root}/etc/pacman.d/gnupg", "--kill", "gpg-agent"],
                    ["sync"],
                    ["umount", "-R", str(mount_root)],
                ],
            )

    def test_execute_install_offline_squashfs_zero_network(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            mount_root = Path(tmpdir) / "mnt"
            bootmnt = Path(tmpdir) / "bootmnt"
            sfs_path = bootmnt / "veyra" / "x86_64" / "airootfs.sfs"
            sfs_path.parent.mkdir(parents=True)
            sfs_path.write_bytes(b"sfs")
            (bootmnt / "veyra" / "boot").mkdir(parents=True)
            (bootmnt / "veyra" / "boot" / "intel-ucode.img").write_bytes(b"ucode")

            (mount_root / "etc").mkdir(parents=True)
            (mount_root / "etc" / "locale.gen").write_text("#en_US.UTF-8 UTF-8\n", encoding="utf-8")
            (mount_root / "etc" / "mkinitcpio.conf").write_text("MODULES=()\n", encoding="utf-8")
            (mount_root / "etc" / "pacman.conf").write_text(
                "[options]\nParallelDownloads = 5\n#[multilib]\n#Include = /etc/pacman.d/mirrorlist\n",
                encoding="utf-8",
            )
            (mount_root / "etc" / "machine-id").write_text("live\n", encoding="utf-8")
            (mount_root / "etc" / "mkinitcpio.conf.d").mkdir(parents=True)
            (mount_root / "etc" / "mkinitcpio.conf.d" / "archiso.conf").write_text("archiso\n", encoding="utf-8")
            (mount_root / "usr" / "lib" / "modules" / "6.12.1-arch1-1").mkdir(parents=True)
            (mount_root / "usr" / "lib" / "modules" / "6.12.1-arch1-1" / "vmlinuz").write_bytes(b"vmlinuz")

            config = {
                "mode": "full-disk",
                "target_disk": "/dev/vda",
                "mount_root": str(mount_root),
                "hostname": "veyra-offline",
                "username": "alex",
                "password": "pw",
                "timezone": "UTC",
                "locale": "en_US.UTF-8",
                "keymap": "us",
                "apps": [],
                "hardware_probe": {
                    "cpuinfo": "vendor_id : GenuineIntel\n",
                    "lspci": "00:02.0 VGA compatible controller: Intel UHD\n",
                    "power_supply": [],
                    "backlight": [],
                    "is_uefi": True,
                },
            }
            plan = build_install_plan(config=config, repo_root=REPO_ROOT, dry_run=False)
            recorded: list[list[str]] = []

            def fake_run(cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
                recorded.append(list(cmd))
                if cmd and cmd[0] == "blkid":
                    return subprocess.CompletedProcess(cmd, 0, stdout="11111111-2222-3333-4444-555555555555\n", stderr="")
                if cmd and cmd[0] == "genfstab":
                    return subprocess.CompletedProcess(
                        cmd,
                        0,
                        stdout="UUID=11111111-2222-3333-4444-555555555555 / btrfs rw,subvol=/@ 0 0\n",
                        stderr="",
                    )
                return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

            def fake_popen(cmd: list[str], **kwargs: object) -> mock.MagicMock:
                recorded.append(list(cmd))
                proc = mock.MagicMock()
                proc.stdout = io.StringIO("ok\n")
                proc.wait.return_value = 0
                return proc

            with (
                mock.patch("installer.veyra_install._run_preflight_checks"),
                mock.patch("installer.veyra_install._find_live_squashfs", return_value=sfs_path),
                mock.patch("installer.offline._copy_host_pacman_keyring", return_value=True),
                mock.patch("installer.veyra_install._ensure_mirrorlist") as mirror_mock,
                mock.patch("installer.veyra_install._ensure_pacman_keyring") as keyring_mock,
                mock.patch("installer.chroot.subprocess.run", side_effect=fake_run),
                mock.patch("installer.runner.subprocess.Popen", side_effect=fake_popen),
            ):
                execute_install_plan(plan, dry_run=False)

            mirror_mock.assert_not_called()
            keyring_mock.assert_not_called()
            self.assertTrue(any(c[0] == "unsquashfs" and str(sfs_path) in c for c in recorded))
            self.assertFalse(any(c[0] == "pacstrap" for c in recorded))
            self.assertFalse(any("pacman" in c and "-Sy" in c for c in recorded))
            self.assertTrue(any(len(c) >= 3 and c[2] == "systemd-machine-id-setup" for c in recorded))
            self.assertEqual((mount_root / "boot" / "vmlinuz-linux").read_bytes(), b"vmlinuz")
            self.assertEqual((mount_root / "boot" / "intel-ucode.img").read_bytes(), b"ucode")
            limine_conf = (mount_root / "boot" / "limine" / "limine.conf").read_text(encoding="utf-8")
            self.assertIn("module_path: boot():/intel-ucode.img", limine_conf)
            self.assertIn("quiet loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0", limine_conf)
            self.assertFalse((mount_root / "etc" / "mkinitcpio.conf.d" / "archiso.conf").exists())
            pacman_conf = (mount_root / "etc" / "pacman.conf").read_text(encoding="utf-8")
            self.assertNotIn("DisableDownloadTimeout", pacman_conf)
            self.assertIn("ParallelDownloads = 10", pacman_conf)

    def test_execute_install_offline_omits_missing_ucode_from_limine_conf(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            mount_root = Path(tmpdir) / "mnt"
            bootmnt = Path(tmpdir) / "bootmnt"
            sfs_path = bootmnt / "veyra" / "x86_64" / "airootfs.sfs"
            sfs_path.parent.mkdir(parents=True)
            sfs_path.write_bytes(b"sfs")

            (mount_root / "etc").mkdir(parents=True)
            (mount_root / "etc" / "locale.gen").write_text("#en_US.UTF-8 UTF-8\n", encoding="utf-8")
            (mount_root / "etc" / "mkinitcpio.conf").write_text("MODULES=()\n", encoding="utf-8")
            (mount_root / "etc" / "pacman.conf").write_text(
                "[options]\nParallelDownloads = 5\n",
                encoding="utf-8",
            )
            (mount_root / "usr" / "lib" / "modules" / "6.12.1-arch1-1").mkdir(parents=True)
            (mount_root / "usr" / "lib" / "modules" / "6.12.1-arch1-1" / "vmlinuz").write_bytes(b"vmlinuz")

            config = {
                "mode": "full-disk",
                "target_disk": "/dev/vda",
                "mount_root": str(mount_root),
                "hostname": "veyra-noucode",
                "username": "alex",
                "password": "pw",
                "timezone": "UTC",
                "locale": "en_US.UTF-8",
                "keymap": "us",
                "apps": [],
                "hardware_probe": {
                    "cpuinfo": "vendor_id : GenuineIntel\n",
                    "lspci": "00:02.0 VGA compatible controller: Intel UHD\n",
                    "power_supply": [],
                    "backlight": [],
                    "is_uefi": True,
                },
            }
            plan = build_install_plan(config=config, repo_root=REPO_ROOT, dry_run=False)

            def fake_run(cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
                if cmd and cmd[0] == "blkid":
                    return subprocess.CompletedProcess(cmd, 0, stdout="11111111-2222-3333-4444-555555555555\n", stderr="")
                if cmd and cmd[0] == "genfstab":
                    return subprocess.CompletedProcess(
                        cmd,
                        0,
                        stdout="UUID=11111111-2222-3333-4444-555555555555 / btrfs rw,subvol=/@ 0 0\n",
                        stderr="",
                    )
                return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

            def fake_popen(cmd: list[str], **kwargs: object) -> mock.MagicMock:
                proc = mock.MagicMock()
                proc.stdout = io.StringIO("ok\n")
                proc.wait.return_value = 0
                return proc

            with (
                mock.patch("installer.veyra_install._run_preflight_checks"),
                mock.patch("installer.veyra_install._find_live_squashfs", return_value=sfs_path),
                mock.patch("installer.offline._copy_host_pacman_keyring", return_value=True),
                mock.patch("installer.offline._is_network_reachable", return_value=False),
                mock.patch("installer.offline.LIVE_BOOTMNT_ROOT", bootmnt),
                mock.patch("installer.chroot.subprocess.run", side_effect=fake_run),
                mock.patch("installer.runner.subprocess.Popen", side_effect=fake_popen),
            ):
                execute_install_plan(plan, dry_run=False)

            self.assertFalse((mount_root / "boot" / "intel-ucode.img").exists())
            limine_conf = (mount_root / "boot" / "limine" / "limine.conf").read_text(encoding="utf-8")
            self.assertNotIn("intel-ucode.img", limine_conf)
            self.assertIn("kernel_path: boot():/vmlinuz-linux", limine_conf)
            self.assertIn("module_path: boot():/initramfs-linux.img", limine_conf)

    def test_plain_tui_wizard_fallback(self) -> None:
        answers = iter(
            [
                "2",
                "/dev/nvme0n1",
                "veyra-tui",
                "alex",
                "UTC",
                "en_US.UTF-8",
                "us",
                "",
                "4",
                "",
                "yes",
            ]
        )
        outputs: list[str] = []
        hw = detect_hardware(
            cpuinfo_text="vendor_id : GenuineIntel\n",
            lspci_text="00:02.0 VGA compatible controller: Intel UHD\n",
            power_supply_entries=[],
            backlight_entries=[],
            is_uefi=True,
        )
        cfg = run_tui_wizard(
            catalog=load_app_catalog(REPO_ROOT),
            hardware=hw,
            dry_run=True,
            input_fn=lambda _: next(answers),
            output_fn=outputs.append,
        )
        self.assertIsNotNone(cfg)
        assert cfg is not None
        self.assertEqual(cfg["mode"], "full-disk")
        self.assertEqual(cfg["target_disk"], "/dev/nvme0n1")
        self.assertEqual(cfg["hostname"], "veyra-tui")
        self.assertEqual(cfg["username"], "alex")
        self.assertEqual(cfg["apps"], ["helix"])

    def test_persist_live_nm_connections_copies_with_0600(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            root = Path(tmpdir)
            src_dir = root / "live-nm"
            src_dir.mkdir(parents=True)
            wifi_file = src_dir / "HomeWifi.nmconnection"
            wifi_content = "[connection]\nid=HomeWifi\ntype=wifi\n[wifi-security]\npsk=secret123\n"
            wifi_file.write_text(wifi_content, encoding="utf-8")
            office_file = src_dir / "Office.nmconnection"
            office_content = "[connection]\nid=Office\ntype=wifi\n"
            office_file.write_text(office_content, encoding="utf-8")
            (src_dir / "nested").mkdir()

            mount_root = root / "mnt"
            mount_root.mkdir()
            events: list[dict[str, object]] = []

            with mock.patch("installer.chroot.os.chmod", wraps=os.chmod) as chmod_mock:
                copied = persist_live_nm_connections(
                    str(mount_root),
                    source_dir=src_dir,
                    progress_cb=events.append,
                )

            self.assertEqual(copied, ["HomeWifi.nmconnection", "Office.nmconnection"])
            dst_dir = mount_root / "etc" / "NetworkManager" / "system-connections"
            dst_wifi = dst_dir / "HomeWifi.nmconnection"
            dst_office = dst_dir / "Office.nmconnection"
            self.assertTrue(dst_wifi.is_file())
            self.assertTrue(dst_office.is_file())
            self.assertFalse((dst_dir / "nested").exists())
            self.assertEqual(dst_wifi.read_text(encoding="utf-8"), wifi_content)
            self.assertEqual(dst_office.read_text(encoding="utf-8"), office_content)
            chmod_calls = [(call.args[0], call.args[1]) for call in chmod_mock.call_args_list]
            self.assertIn((dst_wifi, 0o600), chmod_calls)
            self.assertIn((dst_office, 0o600), chmod_calls)
            if os.name != "nt":
                self.assertEqual(stat.S_IMODE(dst_wifi.stat().st_mode), 0o600)
                self.assertEqual(stat.S_IMODE(dst_office.stat().st_mode), 0o600)
            self.assertTrue(
                any(
                    e.get("type") == "log" and "Persisted 2 NetworkManager connection(s)" in str(e.get("line", ""))
                    for e in events
                )
            )

    def test_persist_live_nm_connections_handles_missing_and_empty_dir(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            root = Path(tmpdir)
            mount_root = root / "mnt"
            mount_root.mkdir()

            missing = persist_live_nm_connections(str(mount_root), source_dir=root / "does-not-exist")
            self.assertEqual(missing, [])
            self.assertFalse((mount_root / "etc" / "NetworkManager" / "system-connections").exists())

            empty_src = root / "empty-nm"
            empty_src.mkdir()
            empty = persist_live_nm_connections(str(mount_root), source_dir=empty_src)
            self.assertEqual(empty, [])
            self.assertFalse((mount_root / "etc" / "NetworkManager" / "system-connections").exists())

    def test_dry_run_does_not_persist_nm_connections(self) -> None:
        hw = detect_hardware(
            cpuinfo_text="vendor_id : GenuineIntel\n",
            lspci_text="00:02.0 VGA compatible controller: Intel UHD\n",
            power_supply_entries=[],
            backlight_entries=[],
            is_uefi=True,
        )
        plan = build_install_plan(
            config={
                "mode": "full-disk",
                "target_disk": "/dev/nvme0n1",
                "hostname": "veyra-dry",
                "username": "alex",
                "timezone": "UTC",
                "locale": "en_US.UTF-8",
                "keymap": "us",
                "apps": [],
            },
            repo_root=REPO_ROOT,
            hardware=hw,
            dry_run=True,
        )
        with mock.patch("installer.veyra_install.persist_live_nm_connections") as persist_mock:
            execute_install_plan(plan, dry_run=True)
        persist_mock.assert_not_called()


if __name__ == "__main__":
    unittest.main()
