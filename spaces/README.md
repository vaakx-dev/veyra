# Agent Spaces (M2)

Agent Spaces isolate project workstreams, coding agents, and Niri workspace sets behind a single keyboard-first switcher (`Mod+Tab`).

## Planned Capabilities

- **Declarative space definitions** under `~/.config/veyra/spaces/<name>.json` (working directory, environment, pinned terminal/editor layout, and agent session hooks).
- **Quickshell switcher** (`shell/components/SpaceSwitcher.qml`) for instant creation, switching, and status glance (running agent, dirty git tree, active workspace).
- **CLI integration** via `veyra space list | create | switch | rm`.
- **Optional isolation** using systemd user scopes or lightweight containers per space.
