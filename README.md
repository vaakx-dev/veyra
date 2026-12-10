# Veyra

Zero-bloat, keyboard-first Arch Linux distribution built around **Niri** and **Quickshell**.

## Stack

| Layer | Component |
|---|---|
| Base | Arch Linux (minimal manifest, no preinstalled user apps) |
| Compositor | [Niri](https://github.com/YaLTeR/niri) (scrollable horizontal columns + vertical workspaces) |
| Desktop UI | [Quickshell](https://quickshell.outfoxxed.me/) (bar, launcher, notifications, OSD, settings, Agent Space switcher, `greetd` greeter) |
| Terminal / Shell / Editor | Foot, Fish, Micro |
| Storage / Boot | Btrfs (Snapper) + Limine (dual-boot safe) |

## Structure

- `base/` — Minimal Arch package manifest (`packages.txt`).
- `config/veyra/` — Single-source-of-truth `theme.json` and `config.json` (overridable under `~/.config/veyra/`).
- `desktop/` — Default configs for Niri, Foot, Fish, and Micro.
- `shell/` — Modular Quickshell QML shell and `greetd` greeter reading live from `config/veyra/`.
- `apps/` — Declarative opt-in app catalog (`catalog.json`).
- `cli/` — `veyra` CLI (`apps`, `theme`, `space`, `update`, `doctor`).
- `spaces/` — Agent Spaces design stub (M2).
- `iso/` & `installer/` — `archiso` profile and Btrfs/Limine installer stubs (M3).

## Customization

User overrides live in `~/.config/veyra/theme.json` and `~/.config/veyra/config.json`. Quickshell watches both files and reloads live without restarting the session.

## CLI

```sh
./cli/veyra help
./cli/veyra apps list
./cli/veyra theme show
./cli/veyra doctor
```
