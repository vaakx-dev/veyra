# Veyra

Zero-bloat, keyboard-first Arch Linux distribution built around **Niri** and **Quickshell**, with isolated headless **Agent Spaces**, a declarative opt-in app catalog, live-reloading JSON theming, and an automated `archiso` + Btrfs/Limine install pipeline.

## Stack

| Layer | Component |
|---|---|
| Base | Arch Linux (minimal package manifest, zero preinstalled user apps) |
| Compositor | [Niri](https://github.com/YaLTeR/niri) (scrollable horizontal columns + vertical workspaces) |
| Desktop UI | [Quickshell](https://quickshell.outfoxxed.me/) (bar, launcher, notifications, OSD, lockscreen, settings panel, Agent Space switcher, `greetd` greeter) |
| Terminal / Shell / Editor | Ghostty, Fish, Micro |
| Agent Spaces | Isolated headless Wayland sessions (`cage` / `niri` + `wayvnc` + `wlvnc` / `grim` / `wtype` / `wl-clipboard`) |
| Storage / Boot | Btrfs (`@`, `@home`, `@var_log`, `@snapshots`) with Snapper + Limine (dual-boot safe) |
| CI & Releases | GitHub Actions validation (`ci.yml`) + privileged `archlinux:latest` ISO builds with `SHA256SUMS` (`release-iso.yml`) |

## Quickstart

### `veyra` CLI

Deploy Veyra's default desktop and Quickshell configs (automatically backing up existing files to `*.bak`) and verify the environment:

```sh
./cli/veyra apply
./cli/veyra doctor
```

Manage opt-in applications from `apps/catalog.json`:

```sh
./cli/veyra apps list
./cli/veyra apps info helix
./cli/veyra apps install helix claude-code
./cli/veyra apps remove helix
```

Other daily commands:

```sh
./cli/veyra lock
./cli/veyra update
./cli/veyra help
```

### Customization & Overrides

Single-source-of-truth defaults live in `config/veyra/theme.json` and `config/veyra/config.json`. User overrides live in `~/.config/veyra/theme.json` and `~/.config/veyra/config.json` and are watched live by Quickshell without restarting the session.

Switch color themes (`monochrome-dark`, `monochrome-light`, `slate`, `warm-mono`) or layout density (`compact`, `balanced`, `spacious`) from the CLI or the Quickshell Settings Panel:

```sh
./cli/veyra theme presets
./cli/veyra theme preset slate
./cli/veyra theme set metrics.gap 10
./cli/veyra theme sync

./cli/veyra config presets
./cli/veyra config preset compact
./cli/veyra config set bar.position bottom
```

`veyra theme sync` generates `~/.config/veyra/{ghostty-theme,niri-theme.kdl,fish-theme.fish}` while preserving user drop-in override files (`~/.config/veyra/{niri.kdl,ghostty.conf,fish.fish}`).

### Agent Spaces

Create and control isolated headless Wayland workspaces for AI agents or background tasks without disturbing the main desktop:

```sh
./cli/veyra space create agent-1 --width 1920 --height 1080 --start
./cli/veyra space list
./cli/veyra space exec agent-1 -- ghostty
./cli/veyra space screenshot agent-1 /tmp/agent-1.png
./cli/veyra space input agent-1 type "ls -la"
./cli/veyra space clipboard agent-1 get
./cli/veyra space attach agent-1
./cli/veyra space stop agent-1
./cli/veyra space destroy agent-1
```

### ISO Build & QEMU Testing

Validate the `archiso` profile on any host:

```sh
bash iso/build.sh --check
bash iso/build.sh --dry-run
```

Build the bootable live/install ISO on an Arch Linux host (or trigger `.github/workflows/release-iso.yml` manually or by pushing a `v*` tag):

```sh
sudo pacman -S --needed archiso
sudo bash iso/build.sh
```

Boot the generated `iso/out/veyra-*.iso` in QEMU/KVM (UEFI with OVMF):

```sh
qemu-img create -f qcow2 veyra-test.qcow2 32G
qemu-system-x86_64 \
  -enable-kvm -m 4096 -smp 4 -cpu host \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.fd \
  -cdrom iso/out/veyra-*.iso \
  -drive file=veyra-test.qcow2,format=qcow2,if=virtio \
  -boot d
```

For legacy BIOS mode, omit the `-drive if=pflash,...` line. The live ISO boots directly into the interactive `veyra-install` TUI (`installer/veyra_install.py`).

## Repository Layout

- `apps/` — Declarative opt-in app catalog (`catalog.json`).
- `base/` — Minimal Arch base package manifest (`packages.txt`).
- `cli/` — `veyra` CLI (`apps`, `theme`, `config`, `apply`, `lock`, `update`, `space`, `doctor`).
- `config/veyra/` — Default `theme.json` and `config.json` tokens.
- `desktop/` — Default configs for Niri, Ghostty, Fish, and Micro.
- `installer/` — Btrfs + Snapper + Limine installer and TUI (`veyra-install`).
- `iso/` — Custom `archiso` profile, live overlay (`greetd`, `systemd-boot`, `syslinux`), and `build.sh`.
- `scripts/` — Static validation and comment-free audit (`validate.py`).
- `shell/` — Modular Quickshell QML shell (`components/`, `config/`, `greeter/greeter.qml`).
- `spaces/` — Headless Wayland Agent Spaces manager and automation bridge.
- `tests/` — Unit tests for CLI, Agent Spaces, and installer (`python -m unittest discover -s tests -v`).
- `.github/workflows/` — Continuous validation (`ci.yml`) and automated ISO release pipeline (`release-iso.yml`).
