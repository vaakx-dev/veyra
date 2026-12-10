from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from installer.bootloader import (
    build_bootloader_config,
    detect_esp_bootloaders,
    generate_limine_conf,
    generate_limine_snapper_sync_script,
)
from installer.disk import BTRFS_MOUNT_OPTS, build_disk_plan
from installer.hardware import detect_hardware
from installer.veyra_install import load_base_packages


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
        )
        self.assertEqual(hw.cpu_vendor, "amd")
        self.assertEqual(hw.microcode_package, "amd-ucode")
        self.assertEqual(hw.microcode_image, "amd-ucode.img")
        self.assertEqual(set(hw.gpu_vendors), {"amd", "nvidia"})
        self.assertTrue(hw.is_laptop)
        self.assertTrue(hw.has_battery)
        self.assertTrue(hw.has_backlight)
        for pkg in (
            "amd-ucode",
            "mesa",
            "vulkan-radeon",
            "libva-mesa-driver",
            "nvidia-dkms",
            "nvidia-utils",
            "egl-wayland",
            "brightnessctl",
            "power-profiles-daemon",
            "iw",
            "bluez",
        ):
            self.assertIn(pkg, hw.packages)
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
        self.assertEqual(hw.env_vars, {})

    def test_amd_desktop(self) -> None:
        cpuinfo = "processor\t: 0\nvendor_id\t: AuthenticAMD\nmodel name\t: AMD Ryzen 9 7950X\n"
        lspci = "03:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Navi 31 [Radeon RX 7900 XTX]\n"
        hw = detect_hardware(
            cpuinfo_text=cpuinfo,
            lspci_text=lspci,
            power_supply_entries=[],
            backlight_entries=[],
        )
        self.assertEqual(hw.cpu_vendor, "amd")
        self.assertEqual(hw.gpu_vendors, ("amd",))
        self.assertFalse(hw.is_laptop)
        for pkg in ("amd-ucode", "mesa", "vulkan-radeon", "libva-mesa-driver"):
            self.assertIn(pkg, hw.packages)
        self.assertNotIn("brightnessctl", hw.packages)


class TestDiskPlanner(unittest.TestCase):
    def test_dual_boot_plan_preserves_esp_and_creates_subvolumes(self) -> None:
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

    def test_full_disk_plan_creates_gpt_esp_and_btrfs(self) -> None:
        plan = build_disk_plan(mode="full-disk", target_disk="/dev/nvme0n1")
        self.assertEqual(plan.mode, "full-disk")
        self.assertTrue(plan.format_efi)
        self.assertEqual(plan.efi_partition, "/dev/nvme0n1p1")
        self.assertEqual(plan.root_partition, "/dev/nvme0n1p2")
        joined = "\n".join(plan.formatted_commands())
        self.assertIn("sgdisk --zap-all /dev/nvme0n1", joined)
        self.assertIn("1:0:+1G", joined)
        self.assertIn("mkfs.fat -F 32 -n VEYRA_EFI /dev/nvme0n1p1", joined)
        self.assertIn("mkfs.btrfs -f -L VEYRA_ROOT /dev/nvme0n1p2", joined)
        for subvol in ("@", "@home", "@snapshots", "@log", "@pkg"):
            self.assertIn(f"btrfs subvolume create /mnt/{subvol}", joined)

    def test_dual_boot_rejects_identical_partitions(self) -> None:
        with self.assertRaises(ValueError):
            build_disk_plan(
                mode="dual-boot",
                efi_partition="/dev/nvme0n1p1",
                root_partition="/dev/nvme0n1p1",
            )


class TestBootloader(unittest.TestCase):
    def test_limine_conf_with_windows_dual_boot_and_snapshots(self) -> None:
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
            include_snapshot_template=True,
        )
        self.assertIn("/Veyra Linux", conf)
        self.assertIn("module_path: boot():/amd-ucode.img", conf)
        self.assertIn("module_path: boot():/initramfs-linux.img", conf)
        self.assertIn(
            "cmdline: root=UUID=11111111-2222-3333-4444-555555555555 rootflags=subvol=@ rw quiet nvidia-drm.modeset=1",
            conf,
        )
        self.assertIn("/Veyra Linux (Snapshots)", conf)
        self.assertIn("rootflags=subvol=@snapshots/1/snapshot rw", conf)
        self.assertIn("/Windows Boot Manager", conf)
        self.assertIn("protocol: efi_chainload", conf)
        self.assertIn("image_path: boot():/EFI/Microsoft/Boot/bootmgfw.efi", conf)

    def test_limine_conf_without_windows_and_snapper_sync_script(self) -> None:
        boot = build_bootloader_config(
            root_uuid="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            efi_partition="/dev/sda1",
            microcode_image="intel-ucode.img",
            existing_esp_paths=[],
        )
        self.assertNotIn("Windows Boot Manager", boot.limine_conf)
        self.assertIn("module_path: boot():/intel-ucode.img", boot.limine_conf)
        sync = generate_limine_snapper_sync_script(
            root_uuid="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            microcode_image="intel-ucode.img",
        )
        self.assertTrue(sync.startswith("#!/usr/bin/env bash\n"))
        self.assertIn("/boot/limine/limine.conf", sync)
        self.assertIn("subvol=@snapshots/%s/snapshot", sync)
        self.assertIn("limine-snapper-sync", boot.pacman_hook)


class TestInstallerEndToEnd(unittest.TestCase):
    def test_dry_run_with_config_file(self) -> None:
        config_payload = {
            "mode": "dual-boot",
            "efi_partition": "/dev/nvme0n1p1",
            "root_partition": "/dev/nvme0n1p5",
            "hostname": "veyra-box",
            "username": "sam",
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
            plan = json.loads(json_proc.stdout)

        for pkg in base_packages:
            self.assertIn(pkg, plan["pacstrap_packages"])
        for hw_pkg in ("amd-ucode", "nvidia-dkms", "vulkan-radeon", "brightnessctl"):
            self.assertIn(hw_pkg, plan["pacstrap_packages"])

        selected_ids = [app["id"] for app in plan["selected_apps"]]
        self.assertEqual(selected_ids, ["helix", "firefox"])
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
        self.assertIn(
            "/opt/veyra/shell/greeter/greeter.qml",
            plan["files_to_write"]["/mnt/etc/greetd/config.toml"],
        )
        self.assertIn("Windows Boot Manager", plan["bootloader"]["limine_conf"])
        self.assertIn("rootflags=subvol=@ rw", plan["bootloader"]["limine_conf"])


if __name__ == "__main__":
    unittest.main()
