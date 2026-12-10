from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

from cli.paths import (
    DEFAULT_CONFIG_DIR,
    atomic_write_json,
    atomic_write_text,
    deep_merge,
    load_resolved,
    load_user_override,
    parse_typed_value,
    set_nested_key,
    split_dry_run,
    user_config_dir,
    xdg_config_home,
)

GENERATED_THEME_FILES: tuple[str, ...] = ("ghostty-theme", "niri-theme.kdl", "fish-theme.fish")

THEME_PRESETS: dict[str, dict[str, Any]] = {
    "monochrome-dark": {
        "name": "veyra-monochrome-dark",
        "mode": "dark",
        "colors": {
            "bg": "#141414",
            "frame": "#141414",
            "canvas": "#1a1a1a",
            "surface": "#1f1f1f",
            "surfaceAlt": "#2a2a2a",
            "raised": "#2a2a2a",
            "surfaceElevated": "#2a2a2a",
            "surfaceHover": "#2e2e2e",
            "border": "#2c2c2c",
            "borderAlpha": "#f2f2f21a",
            "borderFocus": "#525252",
            "fg": "#f2f2f2",
            "text": "#f2f2f2",
            "fgMuted": "#969696",
            "muted": "#969696",
            "fgSubtle": "#6e6e6e",
            "accent": "#f2f2f2",
            "accentFg": "#141414",
            "onAccent": "#141414",
            "onText": "#141414",
            "danger": "#d96b6b",
            "warning": "#d6a45b",
            "success": "#6ec28b",
        },
    },
    "monochrome-light": {
        "name": "veyra-monochrome-light",
        "mode": "light",
        "colors": {
            "bg": "#eeeeee",
            "frame": "#eeeeee",
            "canvas": "#f7f7f7",
            "surface": "#ffffff",
            "surfaceAlt": "#eaeaea",
            "raised": "#eaeaea",
            "surfaceElevated": "#eaeaea",
            "surfaceHover": "#e0e0e0",
            "border": "#d6d6d6",
            "borderAlpha": "#1414141a",
            "borderFocus": "#787878",
            "fg": "#141414",
            "text": "#141414",
            "fgMuted": "#666666",
            "muted": "#666666",
            "fgSubtle": "#8c8c8c",
            "accent": "#141414",
            "accentFg": "#ffffff",
            "onAccent": "#ffffff",
            "onText": "#ffffff",
            "danger": "#c44545",
            "warning": "#b57d2a",
            "success": "#2e8b57",
        },
    },
    "slate": {
        "name": "veyra-slate",
        "mode": "dark",
        "colors": {
            "bg": "#0f141b",
            "frame": "#0f141b",
            "canvas": "#131922",
            "surface": "#161d26",
            "surfaceAlt": "#1e2733",
            "raised": "#1e2733",
            "surfaceElevated": "#1e2733",
            "surfaceHover": "#263241",
            "border": "#2f3d4f",
            "borderAlpha": "#e6edf51a",
            "borderFocus": "#6882a1",
            "fg": "#e6edf5",
            "text": "#e6edf5",
            "fgMuted": "#94a6bc",
            "muted": "#94a6bc",
            "fgSubtle": "#64768c",
            "accent": "#c8d6e6",
            "accentFg": "#0f141b",
            "onAccent": "#0f141b",
            "onText": "#0f141b",
            "danger": "#e07070",
            "warning": "#ddb065",
            "success": "#6dc59a",
        },
    },
    "warm-mono": {
        "name": "veyra-warm-mono",
        "mode": "dark",
        "colors": {
            "bg": "#12100e",
            "frame": "#12100e",
            "canvas": "#161411",
            "surface": "#1a1714",
            "surfaceAlt": "#221f1b",
            "raised": "#221f1b",
            "surfaceElevated": "#221f1b",
            "surfaceHover": "#2b2722",
            "border": "#36312b",
            "borderAlpha": "#f0ece61a",
            "borderFocus": "#72685d",
            "fg": "#f0ece6",
            "text": "#f0ece6",
            "fgMuted": "#a89f94",
            "muted": "#a89f94",
            "fgSubtle": "#746b61",
            "accent": "#e5ded4",
            "accentFg": "#12100e",
            "onAccent": "#12100e",
            "onText": "#12100e",
            "danger": "#d96b6b",
            "warning": "#d8a657",
            "success": "#7db889",
        },
    },
}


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
    radius = metrics["radiusMd"]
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


def cmd_theme(args: list[str]) -> int:
    action = args[0] if args else "show"

    if action == "show":
        print(json.dumps(load_resolved("theme.json"), indent=2))
        return 0

    if action == "path":
        print(f"default: {DEFAULT_CONFIG_DIR / 'theme.json'}")
        print(f"user:    {user_config_dir() / 'theme.json'}")
        return 0

    if action == "presets":
        for preset_id, preset in THEME_PRESETS.items():
            print(f"{preset_id:<18} {preset['mode']:<8} {preset['name']}")
        return 0

    if action == "preset":
        if len(args) < 2:
            print("Usage: veyra theme preset <name>", file=sys.stderr)
            return 1
        preset_name = args[1]
        preset = THEME_PRESETS.get(preset_name)
        if not preset:
            available = ", ".join(THEME_PRESETS)
            print(f"Unknown preset: {preset_name} (available: {available})", file=sys.stderr)
            return 1
        existing = load_user_override("theme.json")
        updated = deep_merge(existing, preset)
        target = user_config_dir() / "theme.json"
        atomic_write_json(target, updated)
        sync_theme_files()
        print(f"Applied preset '{preset_name}' to {target}")
        return 0

    if action == "set":
        if len(args) < 3:
            print("Usage: veyra theme set <dot.key> <value>", file=sys.stderr)
            return 1
        key = args[1]
        value = parse_typed_value(args[2])
        existing = load_user_override("theme.json")
        try:
            updated = set_nested_key(existing, key, value)
        except ValueError as exc:
            print(str(exc), file=sys.stderr)
            return 1
        target = user_config_dir() / "theme.json"
        atomic_write_json(target, updated)
        print(f"Set {key} = {value!r} in {target}")
        return 0

    if action == "reset":
        target = user_config_dir() / "theme.json"
        if target.exists():
            target.unlink()
        sync_theme_files()
        print(f"Reset theme overrides ({target})")
        return 0

    if action == "sync":
        remaining, dry_run = split_dry_run(args[1:])
        if remaining:
            print("Usage: veyra theme sync [--dry-run]", file=sys.stderr)
            return 1
        written = sync_theme_files(dry_run=dry_run)
        prefix = "[dry-run] sync" if dry_run else "Synced"
        for path in written:
            print(f"{prefix} {path}")
        return 0

    print(
        "Usage: veyra theme [show | path | presets | preset <name> | "
        "set <dot.key> <value> | reset | sync]",
        file=sys.stderr,
    )
    return 1
