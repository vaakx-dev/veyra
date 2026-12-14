from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

from cli.paths import (
    atomic_write_text,
    load_resolved,
    split_dry_run,
    user_config_dir,
    xdg_config_home,
)
from cli.settings_cli import dispatch_settings_cli, merge_override

GENERATED_THEME_FILES: tuple[str, ...] = ("ghostty-theme", "niri-theme.kdl", "fish-theme.fish")


def strip_hex(color: str) -> str:
    return color.lstrip("#")


def render_ghostty_theme(theme: dict[str, Any]) -> str:
    colors = theme["colors"]
    mode = theme.get("mode", "dark")
    bg = strip_hex(colors["bg"])
    fg = strip_hex(colors["fg"])
    surface_alt = strip_hex(colors.get("surfaceAlt", colors["surfaceElevated"]))
    border_focus = strip_hex(colors["borderFocus"])
    fg_muted = strip_hex(colors["fgMuted"])
    accent = strip_hex(colors["accent"])
    on_accent = strip_hex(colors.get("onAccent", colors["accentFg"]))
    danger = strip_hex(colors["danger"])
    warning = strip_hex(colors["warning"])
    success = strip_hex(colors["success"])

    if mode == "light":
        regular4, regular5, regular6 = "3b6ea5", "6f52a3", "2f7d7d"
        bright4, bright5, bright6 = "4d82bc", "8467b8", "3e9696"
    else:
        regular4, regular5, regular6 = "7a9ec2", "a68ec2", "6eb5b5"
        bright4, bright5, bright6 = "96b5d4", "bca8d4", "8bc9c9"

    lines = [
        f"background = {bg}",
        f"foreground = {fg}",
        f"cursor-color = {fg}",
        f"selection-background = {accent}",
        f"selection-foreground = {on_accent}",
        f"palette = 0={surface_alt}",
        f"palette = 1={danger}",
        f"palette = 2={success}",
        f"palette = 3={warning}",
        f"palette = 4={regular4}",
        f"palette = 5={regular5}",
        f"palette = 6={regular6}",
        f"palette = 7={fg_muted}",
        f"palette = 8={border_focus}",
        f"palette = 9={danger}",
        f"palette = 10={success}",
        f"palette = 11={warning}",
        f"palette = 12={bright4}",
        f"palette = 13={bright5}",
        f"palette = 14={bright6}",
        f"palette = 15={fg}",
    ]
    return "\n".join(lines) + "\n"


def render_niri_theme(theme: dict[str, Any]) -> str:
    colors = theme["colors"]
    metrics = theme["metrics"]
    gap = metrics["gap"]
    border_width = metrics["borderWidth"]
    radius = metrics["radius"]
    active = colors["borderFocus"]
    inactive = colors["border"]

    lines = [
        "layout {",
        f"    gaps {gap}",
        "    focus-ring {",
        f"        width {border_width}",
        f'        active-color "{active}"',
        f'        inactive-color "{inactive}"',
        "    }",
        "    border {",
        f"        width {border_width}",
        f'        active-color "{active}"',
        f'        inactive-color "{inactive}"',
        "    }",
        "}",
        "",
        "window-rule {",
        f"    geometry-corner-radius {radius}",
        "    clip-to-geometry true",
        "}",
    ]
    return "\n".join(lines) + "\n"


def render_fish_theme(theme: dict[str, Any]) -> str:
    colors = theme["colors"]
    fg = strip_hex(colors["fg"])
    fg_muted = strip_hex(colors["fgMuted"])
    fg_subtle = strip_hex(colors["fgSubtle"])
    accent = strip_hex(colors["accent"])
    danger = strip_hex(colors["danger"])
    warning = strip_hex(colors["warning"])
    success = strip_hex(colors["success"])

    lines = [
        f"set -g fish_color_normal {fg}",
        f"set -g fish_color_command {accent}",
        f"set -g fish_color_param {fg}",
        f"set -g fish_color_quote {success}",
        f"set -g fish_color_redirection {warning}",
        f"set -g fish_color_end {fg_muted}",
        f"set -g fish_color_error {danger}",
        f"set -g fish_color_comment {fg_subtle}",
        f"set -g fish_color_autosuggestion {fg_subtle}",
        f"set -g fish_color_operator {warning}",
        f"set -g veyra_prompt_pwd_color {fg_muted}",
        f"set -g veyra_prompt_error_color {danger}",
        f"set -g veyra_prompt_symbol_color {fg}",
    ]
    return "\n".join(lines) + "\n"


def render_gtk_settings(theme: dict[str, Any]) -> str:
    prefer_dark = 0 if theme.get("mode", "dark") == "light" else 1
    return f"[Settings]\ngtk-application-prefer-dark-theme={prefer_dark}\n"


def sync_gsettings_color_scheme(mode: str, *, dry_run: bool = False) -> None:
    if dry_run or os.environ.get("VEYRA_SKIP_GSETTINGS") == "1":
        return
    if not shutil.which("gsettings"):
        return
    scheme = "prefer-light" if mode == "light" else "prefer-dark"
    subprocess.run(
        ["gsettings", "set", "org.gnome.desktop.interface", "color-scheme", scheme],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )


def sync_theme_files(*, dry_run: bool = False) -> list[Path]:
    theme = load_resolved("theme.json")
    target_dir = user_config_dir()
    xdg_home = xdg_config_home()
    gtk_settings = render_gtk_settings(theme)
    outputs = [
        (target_dir / "ghostty-theme", render_ghostty_theme(theme)),
        (target_dir / "niri-theme.kdl", render_niri_theme(theme)),
        (target_dir / "fish-theme.fish", render_fish_theme(theme)),
        (xdg_home / "gtk-3.0" / "settings.ini", gtk_settings),
        (xdg_home / "gtk-4.0" / "settings.ini", gtk_settings),
    ]
    written: list[Path] = []
    for path, content in outputs:
        if not dry_run:
            atomic_write_text(path, content)
        written.append(path)
    sync_gsettings_color_scheme(theme.get("mode", "dark"), dry_run=dry_run)
    return written


def _load_theme_presets() -> dict[str, dict[str, Any]]:
    from cli.theme_presets import THEME_PRESETS

    return THEME_PRESETS


def _apply_theme_preset(preset_name: str, preset: dict[str, Any]) -> None:
    target = merge_override("theme.json", preset)
    sync_theme_files()
    print(f"Applied preset '{preset_name}' to {target}")


def _cmd_theme_sync(rest: list[str]) -> int:
    remaining, dry_run = split_dry_run(rest)
    if remaining:
        print("Usage: veyra theme sync [--dry-run]", file=sys.stderr)
        return 1
    written = sync_theme_files(dry_run=dry_run)
    prefix = "[dry-run] sync" if dry_run else "Synced"
    for path in written:
        print(f"{prefix} {path}")
    return 0


def cmd_theme(args: list[str]) -> int:
    return dispatch_settings_cli(
        "theme",
        "theme.json",
        args,
        presets_loader=_load_theme_presets,
        format_preset=lambda preset_id, preset: f"{preset_id:<18} {preset['mode']:<8} {preset['name']}",
        apply_preset=_apply_theme_preset,
        preset_usage="Usage: veyra theme preset <name>",
        unknown_preset_label="Unknown preset",
        usage_text=(
            "Usage: veyra theme [show | path | presets | preset <name> | "
            "set <dot.key> <value> | reset | sync]"
        ),
        on_reset=sync_theme_files,
        extra_actions={"sync": _cmd_theme_sync},
    )
