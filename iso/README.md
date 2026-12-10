# Veyra ISO Profile (M3)

Custom `archiso` profile for building a bootable Veyra live image.

## Planned Layout

- `profiledef.sh` — `archiso` metadata, image permissions, and squashfs settings.
- `packages.x86_64` — generated from `../base/packages.txt` plus live-environment tools.
- `airootfs/` — overlay injecting `config/veyra/`, `desktop/`, `shell/`, `cli/veyra`, and `greetd` configuration.
- `efiboot/` & `syslinux/` — UEFI/BIOS live boot entries.

## Build Target

```sh
mkarchiso -v -w iso/work -o iso/out iso/
```
