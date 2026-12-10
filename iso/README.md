# Veyra ISO Profile (M3)

Custom `archiso` profile for building a bootable Veyra live and install image (UEFI + BIOS).

## Layout

- `profile/profiledef.sh` — `archiso` metadata, bootmodes, squashfs settings, and executable permissions.
- `profile/packages.x86_64` — live environment tools (`python`, `btrfs-progs`, `snapper`, `limine`, `efibootmgr`, `networkmanager`, `arch-install-scripts`, disk/network utilities).
- `profile/pacman.conf` — Arch pacman config with `ParallelDownloads = 5`, `Color`, `core`, `extra`, and `multilib`.
- `profile/airootfs/` — live overlay (`greetd` Niri + Quickshell greeter config, TTY1 root autologin, `.bash_profile` launching `veyra-install`).
- `profile/efiboot/` & `profile/syslinux/` — UEFI and BIOS boot entries.
- `build.sh` — stages the Veyra repository payload into `/opt/veyra`, links `/usr/local/bin/veyra` and `/usr/local/bin/veyra-install`, and runs `mkarchiso`.

## Validate and Build

Validate the profile and payload layout on any host:

```bash
./iso/build.sh --check
./iso/build.sh --dry-run
```

Build the ISO on an Arch Linux host with `archiso` installed:

```bash
sudo pacman -S --needed archiso
sudo ./iso/build.sh
```

The generated image is written to `iso/out/veyra-*.iso`.

## Test in QEMU / KVM

Create a test disk image:

```bash
qemu-img create -f qcow2 veyra-test.qcow2 32G
```

Boot in UEFI mode (OVMF):

```bash
qemu-system-x86_64 \
  -enable-kvm \
  -m 4096 \
  -smp 4 \
  -cpu host \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.fd \
  -cdrom iso/out/veyra-*.iso \
  -drive file=veyra-test.qcow2,format=qcow2,if=virtio \
  -boot d
```

Boot in legacy BIOS mode:

```bash
qemu-system-x86_64 \
  -enable-kvm \
  -m 4096 \
  -smp 4 \
  -cpu host \
  -cdrom iso/out/veyra-*.iso \
  -drive file=veyra-test.qcow2,format=qcow2,if=virtio \
  -boot d
```
