# Veyra

Minimal, keyboard-first Arch Linux with Niri, Quickshell, Ghostty, Btrfs/Limine, and isolated Agent Spaces.

## Stack

- **Compositor:** Niri
- **Shell:** Quickshell (bar, launcher, OSD, lockscreen, settings, `greetd` greeter)
- **Terminal / Shell / Editor:** Ghostty, Fish, Micro
- **Storage / Boot:** Btrfs + Snapper (`root` & `home`), Limine
- **Agent Spaces:** Isolated headless Wayland sessions (`cage`/`niri` + `wayvnc`)
- **Agent Hub:** Central `~/.config/veyra/agents/` (`AGENTS.md` + `skills/`) linked into Claude, Codex, and `~/.agents`

## CLI

```sh
veyra apply
veyra doctor
veyra apps list | install <id> | remove <id>
veyra theme presets | preset <name> | sync
veyra agents list | sync
veyra space create <name> --start
veyra space start <name> --snapshot
veyra snapshot list | create [desc] | rollback <id> | delete <id>
```

## Build ISO

```sh
sudo bash iso/build.sh
```
