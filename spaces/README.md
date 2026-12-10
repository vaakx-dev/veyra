# Isolated Agent Spaces (M2)

Agent Spaces run isolated headless Wayland sessions so coding agents and background GUI workflows operate with their own `WAYLAND_DISPLAY`, clipboard, pointer, and keyboard focus without interfering with the user's Niri desktop.

## Architecture

- **Session Manager (`spaces/manager.py`)**:
  - Validates slug names (`^[a-z0-9][a-z0-9_-]{0,31}$`) and assigns a dedicated `WAYLAND_DISPLAY=veyra-space-<name>`.
  - Persists atomic JSON state under `$VEYRA_SPACES_DIR` (or `~/.config/veyra/spaces/<name>.json`) with resolution (`1920x1080` default), PID, status (`stopped` / `running`), isolated clipboard store, and VNC socket/port.
  - Launches a headless Wayland compositor (`cage`, `labwc`, or `weston`) with `WLR_BACKENDS=headless`, `WLR_LIBINPUT_NO_DEVICES=1`, and `WAYLAND_DISPLAY=veyra-space-<name>`, paired with `wayvnc` bound to the space's local unix socket.
  - Reconciles live process state via PID liveness checks.
- **Agent Control Bridge (`spaces/bridge.py`)**:
  - Builds a strictly scoped Wayland environment (`WAYLAND_DISPLAY`, `GDK_BACKEND=wayland`, `QT_QPA_PLATFORM=wayland`, `SDL_VIDEODRIVER=wayland`, `MOZ_ENABLE_WAYLAND=1`, `XDG_SESSION_DESKTOP=veyra-space`, `VEYRA_SPACE=<name>`) while stripping parent session sockets.
  - Provides `exec`, `screenshot` (`grim`), `input` (`wtype`/`wlrctl`/`ydotool`), `clipboard` (`wl-paste`/`wl-copy`), and `attach` (`wlvncc`/`vncviewer` inside the user's Niri session).
- **Quickshell UI (`shell/components/SpaceSwitcher.qml`, `shell/components/Bar.qml`)**:
  - Polls `veyra space list --json` to display live running space counts in the top bar and manage spaces (create, start/stop, attach, destroy) from the switcher (`Mod+Tab`).

## CLI Commands

```sh
veyra space list [--json]
veyra space create <name> [--width W] [--height H] [--start] [--dry-run]
veyra space start <name> [--dry-run]
veyra space stop <name> [--dry-run]
veyra space destroy <name> [--force] [--dry-run]
veyra space attach <name> [--fullscreen] [--dry-run]
veyra space exec <name> -- <cmd...> [--dry-run]
veyra space screenshot <name> [output] [--dry-run]
veyra space input <name> <type|key|move|click> [args...] [--dry-run]
veyra space clipboard <name> <get|set> [text] [--dry-run]
```
