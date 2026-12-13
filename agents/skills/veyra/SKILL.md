---
name: veyra
description: Manage Veyra OS configuration, themes, apps, Btrfs snapshots, central agent hub, and isolated Agent Spaces.
---

# Veyra

## Stack

- **Compositor / Shell:** Niri + Quickshell (`~/.config/quickshell/veyra/`)
- **Terminal / Shell / Editor:** Ghostty, Fish, Micro
- **Storage / Boot:** Btrfs + Snapper (`root`, `home`), Limine
- **Agent Hub:** `~/.config/veyra/agents/AGENTS.md` and `skills/` linked into `~/.claude`, `~/.codex`, and `~/.agents`

## CLI

- `veyra apply [--dry-run]` — deploy configs, sync theme + GTK, sync central agent hub
- `veyra request /absolute/program [args...]` — for authorized administrator tasks, send one command to the desktop shield for Polkit approval. Use direct arguments, never supply passwords or secrets. Respect denial.
- `veyra doctor` — validate repo defaults, user JSON overrides, theme fragments, and binaries
- `veyra apps list|info|install|remove <id>` — manage opt-in apps from `apps/catalog.json`
- `veyra theme presets|preset <name>|set <key> <val>|reset|sync` — manage theme and sync Ghostty/Niri/Fish/GTK
- `veyra config presets|preset <name>|set <key> <val>|reset` — manage layout presets and `config.json`
- `veyra snapshot list|create [desc]|rollback <id>|delete <id>` — manage Snapper snapshots (`--config root|home`)
- `veyra agents list|sync [--dry-run]` — inspect and sync central `AGENTS.md` and `skills/`
- `veyra agents sand status|enable|disable|open|serve [--dry-run]` — manage opt-in Sand agent hub integration (`~/.sand/agents/veyra`) and launch Sand CLI
- `veyra space ...` — manage isolated headless Wayland Agent Spaces

## Overrides (`~/.config/veyra/`)

- `theme.json`, `config.json` — merged over repo defaults
- `niri.kdl`, `ghostty.conf`, `fish.fish` — user fragments preserved across `veyra apply` and `veyra update`
- `agents/AGENTS.md`, `agents/skills/` — user instructions and skills preserved across `veyra agents sync`

## Agent Spaces Workflow

```sh
veyra space create work --width 1920 --height 1080
veyra space start work --snapshot
veyra space exec work -- ghostty
veyra space screenshot work /tmp/work.png
veyra space input work type "hello"
veyra space clipboard work get
veyra space attach work
veyra space stop work
veyra space destroy work
```
