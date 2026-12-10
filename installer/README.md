# Veyra Installer (M3)

Minimal TUI/CLI installer targeting Btrfs + Snapper + Limine with safe dual-boot defaults.

## Design Goals

- **Dual-boot safe**: reuse an existing EFI System Partition (ESP) without formatting it; never overwrite other OS bootloaders.
- **Limine boot manager**: install Limine to the ESP and auto-register Veyra plus discovered Windows/Linux entries.
- **Btrfs layout**: flat subvolumes (`@`, `@home`, `@log`, `@pkg`, `@snapshots`) mounted with `zstd` compression and wired to Snapper + `snap-pac`.
- **Zero-bloat install**: pacstrap from `base/packages.txt`, enable `NetworkManager`, `bluetooth`, `power-profiles-daemon`, and `greetd`, then hand off optional apps to `veyra apps`.
