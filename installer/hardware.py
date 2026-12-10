from __future__ import annotations

import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

NVIDIA_WAYLAND_ENV: dict[str, str] = {
    "LIBVA_DRIVER_NAME": "nvidia",
    "GBM_BACKEND": "nvidia-drm",
    "__GLX_VENDOR_LIBRARY_NAME": "nvidia",
    "NVD_BACKEND": "direct",
}

NVIDIA_KMS_MODULES: tuple[str, ...] = (
    "nvidia",
    "nvidia_modeset",
    "nvidia_uvm",
    "nvidia_drm",
)

GPU_PACKAGES: dict[str, tuple[str, ...]] = {
    "amd": ("mesa", "vulkan-radeon", "libva-mesa-driver"),
    "intel": ("mesa", "vulkan-intel", "intel-media-driver"),
    "nvidia": ("linux-headers", "nvidia-dkms", "nvidia-utils", "egl-wayland"),
}

LAPTOP_PACKAGES: tuple[str, ...] = (
    "brightnessctl",
    "power-profiles-daemon",
    "iw",
    "bluez",
)


@dataclass(frozen=True)
class HardwareProfile:
    cpu_vendor: str
    microcode_package: str | None
    microcode_image: str | None
    gpu_vendors: tuple[str, ...]
    is_laptop: bool
    has_battery: bool
    has_backlight: bool
    packages: tuple[str, ...]
    env_vars: dict[str, str]
    kernel_params: tuple[str, ...]
    is_uefi: bool = True

    def to_dict(self) -> dict[str, object]:
        return {
            "cpu_vendor": self.cpu_vendor,
            "microcode_package": self.microcode_package,
            "microcode_image": self.microcode_image,
            "gpu_vendors": list(self.gpu_vendors),
            "is_laptop": self.is_laptop,
            "has_battery": self.has_battery,
            "has_backlight": self.has_backlight,
            "is_uefi": self.is_uefi,
            "packages": list(self.packages),
            "env_vars": dict(self.env_vars),
            "kernel_params": list(self.kernel_params),
        }


def _read_cpuinfo() -> str:
    cpuinfo = Path("/proc/cpuinfo")
    if cpuinfo.is_file():
        return cpuinfo.read_text(encoding="utf-8", errors="ignore")
    return ""


def _run_lspci() -> str:
    try:
        result = subprocess.run(
            ["lspci"],
            capture_output=True,
            text=True,
            check=False,
        )
        return result.stdout
    except OSError:
        return ""


def _list_sys_class(subdir: str) -> list[str]:
    base = Path("/sys/class") / subdir
    if not base.is_dir():
        return []
    return sorted(entry.name for entry in base.iterdir())


def detect_uefi(sys_efi_path: Path | None = None) -> bool:
    target = Path("/sys/firmware/efi") if sys_efi_path is None else sys_efi_path
    return target.is_dir()


def detect_cpu_vendor(cpuinfo_text: str | None = None) -> str:
    text = _read_cpuinfo() if cpuinfo_text is None else cpuinfo_text
    lower = text.lower()
    if "genuineintel" in lower or re.search(r"vendor_id\s*:\s*intel", lower):
        return "intel"
    if "authenticamd" in lower or re.search(r"vendor_id\s*:\s*amd", lower):
        return "amd"
    return "unknown"


def detect_gpu_vendors(lspci_text: str | None = None) -> tuple[str, ...]:
    text = _run_lspci() if lspci_text is None else lspci_text
    found: list[str] = []
    display_re = re.compile(r"(vga compatible controller|3d controller|display controller)", re.IGNORECASE)
    for line in text.splitlines():
        if not display_re.search(line):
            continue
        lower = line.lower()
        if any(token in lower for token in ("nvidia", "geforce", "quadro", "rtx", "gtx")):
            if "nvidia" not in found:
                found.append("nvidia")
        if any(token in lower for token in ("amd", "ati ", "radeon", "advanced micro devices")):
            if "amd" not in found:
                found.append("amd")
        if "intel" in lower:
            if "intel" not in found:
                found.append("intel")
    return tuple(found)


def detect_laptop_traits(
    power_supply_entries: list[str] | None = None,
    backlight_entries: list[str] | None = None,
) -> tuple[bool, bool, bool]:
    power = _list_sys_class("power_supply") if power_supply_entries is None else list(power_supply_entries)
    backlight = _list_sys_class("backlight") if backlight_entries is None else list(backlight_entries)
    has_battery = any(entry.upper().startswith("BAT") for entry in power)
    has_backlight = len(backlight) > 0
    is_laptop = has_battery or has_backlight
    return is_laptop, has_battery, has_backlight


def _dedupe(items: list[str]) -> tuple[str, ...]:
    seen: set[str] = set()
    ordered: list[str] = []
    for item in items:
        if item and item not in seen:
            seen.add(item)
            ordered.append(item)
    return tuple(ordered)


def detect_hardware(
    cpuinfo_text: str | None = None,
    lspci_text: str | None = None,
    power_supply_entries: list[str] | None = None,
    backlight_entries: list[str] | None = None,
    is_uefi: bool | None = None,
) -> HardwareProfile:
    cpu_vendor = detect_cpu_vendor(cpuinfo_text)
    gpu_vendors = detect_gpu_vendors(lspci_text)
    is_laptop, has_battery, has_backlight = detect_laptop_traits(
        power_supply_entries=power_supply_entries,
        backlight_entries=backlight_entries,
    )
    uefi_enabled = detect_uefi() if is_uefi is None else bool(is_uefi)

    microcode_package: str | None = None
    microcode_image: str | None = None
    packages: list[str] = []
    env_vars: dict[str, str] = {}
    kernel_params: list[str] = []

    if cpu_vendor == "intel":
        microcode_package = "intel-ucode"
        microcode_image = "intel-ucode.img"
        packages.append(microcode_package)
    elif cpu_vendor == "amd":
        microcode_package = "amd-ucode"
        microcode_image = "amd-ucode.img"
        packages.append(microcode_package)

    for vendor in gpu_vendors:
        packages.extend(GPU_PACKAGES.get(vendor, ()))

    if "nvidia" in gpu_vendors:
        env_vars.update(NVIDIA_WAYLAND_ENV)
        kernel_params.append("nvidia-drm.modeset=1")

    if is_laptop:
        packages.extend(LAPTOP_PACKAGES)

    return HardwareProfile(
        cpu_vendor=cpu_vendor,
        microcode_package=microcode_package,
        microcode_image=microcode_image,
        gpu_vendors=gpu_vendors,
        is_laptop=is_laptop,
        has_battery=has_battery,
        has_backlight=has_backlight,
        packages=_dedupe(packages),
        env_vars=env_vars,
        kernel_params=tuple(kernel_params),
        is_uefi=uefi_enabled,
    )
