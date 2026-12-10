# Veyra Agent Instructions

- **Stack:** Arch Linux, Niri, Quickshell, Ghostty, Fish, Micro, Btrfs + Snapper + Limine, Agent Spaces.
- **Overrides:** Never edit deployed defaults in `~/.config/niri/config.kdl`, `~/.config/ghostty/config`, or `~/.config/fish/config.fish` directly. Put user changes in `~/.config/veyra/` (`theme.json`, `config.json`, `niri.kdl`, `ghostty.conf`, `fish.fish`) and run `veyra theme sync` or `veyra apply`.
- **Snapshots:** Run `veyra snapshot create "<desc>"` before risky OS, package, or bootloader changes.
- **Spaces:** Use `veyra space` for isolated GUI/agent tasks (`veyra space start <name> --snapshot`).
- **Discipline:** Keep changes minimal and clean. Zero bloat, no unnecessary files, no noise.
