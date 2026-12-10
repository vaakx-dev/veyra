# Veyra Installer (M3)

Pure Python 3 stdlib keyboard-driven TUI/CLI installer targeting Btrfs + Snapper + Limine with safe dual-boot defaults.

## Modules

- `hardware.py` — detects CPU microcode (`intel-ucode` / `amd-ucode`), GPU drivers (AMD, Intel, Nvidia + Wayland env vars), and laptop traits (`brightnessctl`, `power-profiles-daemon`, `iw`, `bluez`).
- `disk.py` — dual-boot-safe Btrfs + Snapper planner (`@`, `@home`, `@snapshots`, `@log`, `@pkg` with `noatime,compress=zstd:1`). In `dual-boot` mode, the existing EFI System Partition is reused and never formatted.
- `bootloader.py` — Limine `limine.conf` generator with Veyra Linux, fallback, snapshot rollback template, `limine-snapper-sync` hook script, and automatic Windows Boot Manager / other OS EFI chainload detection.
- `tui.py` — 5-step keyboard-driven terminal wizard (disk, system/user, hardware review, opt-in app picker from `apps/catalog.json`, summary confirmation).
- `veyra_install.py` — executable entrypoint supporting interactive mode, `--config <plan.json>`, `--dry-run`, and `--json`.

## Usage

Interactive wizard (from the Veyra live ISO or any terminal):

```bash
python3 installer/veyra_install.py
```

Dry-run with a JSON config file (safe to run on any OS):

```bash
python3 installer/veyra_install.py --dry-run --config plan.json
```

Example `plan.json` for dual-boot:

```json
{
  "mode": "dual-boot",
  "efi_partition": "/dev/nvme0n1p1",
  "root_partition": "/dev/nvme0n1p5",
  "hostname": "veyra",
  "username": "alex",
  "timezone": "UTC",
  "locale": "en_US.UTF-8",
  "keymap": "us",
  "apps": ["helix", "firefox"]
}
```
