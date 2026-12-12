# Isolated Agent Spaces (M2)

Agent Spaces run isolated headless Wayland sessions so coding agents and background GUI workflows operate with their own `WAYLAND_DISPLAY`, clipboard, pointer, and keyboard focus without interfering with the user's Niri desktop.

Select **Agent Spaces** under **Optional apps** during installation, or use `veyra apps install agent-spaces`. The bundle installs Sway, WayVNC, TigerVNC, wtype, grim, wl-clipboard and Xwayland Satellite. Shared desktop tools stay installed when the option is skipped. Installing missing packages requires access to the package repositories.

## Session behaviour

- Each space runs headless Sway in a private runtime directory. Veyra discovers the socket inside that directory and checks the requested resolution before starting WayVNC.
- TigerVNC attaches through the private Unix socket. Clipboard sync with the viewer is disabled. Use the clipboard commands below to transfer text intentionally.
- Keyboard input uses wtype. Pointer commands use the space’s own Sway IPC socket. Screenshots use grim.
- Spaces isolate desktop interaction. Processes still run as your user with access to your files. Use a separate account or VM for untrusted applications.
- Use Super+Tab for the space switcher. A space created with a previous backend needs to be stopped and started again.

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
