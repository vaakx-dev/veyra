# Veyra

Minimal, keyboard-first Arch Linux with Niri, Quickshell, Ghostty, Btrfs/Limine, and isolated Agent Spaces.

## Stack

- **Compositor:** Niri
- **Shell:** Quickshell (bar, launcher, OSD, lockscreen, settings, `greetd` greeter)
- **Terminal / Shell / Editor:** Ghostty, Fish, Micro
- **Storage / Boot:** Btrfs + Snapper (`root` & `home`), Limine
- **Agent Spaces:** [Optional headless Sway sessions](spaces/README.md) with WayVNC and TigerVNC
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

## Working on Veyra

- Edit desktop templates in `desktop/` and Quickshell components in `shell/`. Keep personal overrides in `~/.config/veyra/`. Run `./cli/veyra apply` to deploy the checkout.
- Settings pages register their title, icon and controls in `shell/components/SettingsPanel.qml`. Hardware queries and changes go through `cli/preferences.py`. Niri configuration is generated in `cli/desktop.py`, and `cli/session.py` manages jobs that run after sign-in.
- Add optional apps to `apps/catalog.json`. The installer uses `installer/pacman.py` to resolve packages for both planning and installation.
- Run `python -m unittest discover -s tests` and `python scripts/validate.py` before committing.

## Build ISO

```sh
sudo bash iso/build.sh
```
