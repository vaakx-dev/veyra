from __future__ import annotations

import json
import sys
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
    user_config_dir,
)
from cli.theme import sync_theme_files


def sync_input_settings() -> None:
    settings = load_resolved("config.json")
    options = settings.get("input", {})
    focus = 'focus-follows-mouse max-scroll-amount="0%"' if settings.get("desktop", {}).get("focus", True) else ""
    if not isinstance(options, dict):
        options = {}

    def number(key: str, default: int, low: int, high: int) -> int:
        value = options.get(key)
        return value if type(value) is int and low <= value <= high else default

    pad = [item for key, item in (("tap", "tap"), ("natural", "natural-scroll"), ("dwt", "dwt"))
           if options.get(key, True)]
    speed = number("pointerSpeed", 50, 0, 100) / 50 - 1
    rate = number("repeatRate", 35, 1, 100)
    delay = number("repeatDelay", 250, 100, 1000)
    layout = options.get("layout", "us")
    if layout not in ("us", "gb", "de", "fr", "es"):
        layout = "us"
    mouse = ['accel-profile "flat"'] if options.get("acceleration") is False else []
    if options.get("leftHanded"):
        mouse.append("left-handed")
    from cli.desktop import layout as desktop_layout
    content = f'''input {{
    {focus}
    keyboard {{
        xkb {{ layout "{layout}"; }}
        repeat-delay {delay}
        repeat-rate {rate}
    }}
    touchpad {{
        {"; ".join(pad)}{";" if pad else ""}
        accel-speed {speed:.2f}
    }}
    mouse {{
        accel-speed {speed:.2f}
        {"; ".join(mouse)}{";" if mouse else ""}
    }}
}}
'''
    atomic_write_text(user_config_dir() / "niri-input.kdl", content + desktop_layout(settings))


CONFIG_PRESETS: dict[str, dict[str, Any]] = {
    "compact": {
        "description": "Dense layout for small screens or maximum workspace",
        "config": {
            "bar": {
                "height": 28,
                "margin": 4,
            },
        },
        "theme": {
            "metrics": {
                "radius": 6,
                "radiusControl": 4,
                "radiusInner": 3,
                "gap": 4,
                "padding": 4,
                "rowHeight": 26,
                "radiusSm": 3,
                "radiusMd": 4,
                "radiusLg": 6,
                "paddingSm": 4,
                "paddingMd": 8,
                "paddingLg": 12,
            },
            "typography": {
                "sizeXs": 10,
                "sizeSm": 11,
                "sizeMd": 12,
                "fontSize": 12,
                "sizeLg": 15,
                "sizeXl": 20,
            },
        },
    },
    "balanced": {
        "description": "Default Veyra spacing, radii, and typography",
        "config": {
            "bar": {
                "height": 30,
                "margin": 8,
            },
        },
        "theme": {
            "metrics": {
                "radius": 6,
                "radiusControl": 4,
                "radiusInner": 3,
                "gap": 8,
                "padding": 4,
                "rowHeight": 28,
                "radiusSm": 3,
                "radiusMd": 4,
                "radiusLg": 6,
                "paddingSm": 6,
                "paddingMd": 10,
                "paddingLg": 16,
            },
            "typography": {
                "sizeXs": 12,
                "sizeSm": 13,
                "sizeMd": 14,
                "fontSize": 14,
                "sizeLg": 16,
                "sizeXl": 22,
            },
        },
    },
    "spacious": {
        "description": "Relaxed spacing and larger typography for HiDPI displays",
        "config": {
            "bar": {
                "height": 40,
                "margin": 12,
            },
        },
        "theme": {
            "metrics": {
                "radius": 6,
                "radiusControl": 4,
                "radiusInner": 3,
                "gap": 12,
                "padding": 6,
                "rowHeight": 32,
                "radiusSm": 3,
                "radiusMd": 4,
                "radiusLg": 6,
                "paddingSm": 8,
                "paddingMd": 12,
                "paddingLg": 20,
            },
            "typography": {
                "sizeXs": 12,
                "sizeSm": 13,
                "sizeMd": 15,
                "fontSize": 15,
                "sizeLg": 17,
                "sizeXl": 24,
            },
        },
    },
}


def cmd_config(args: list[str]) -> int:
    action = args[0] if args else "show"

    if action == "show":
        print(json.dumps(load_resolved("config.json"), indent=2))
        return 0

    if action == "path":
        print(f"default: {DEFAULT_CONFIG_DIR / 'config.json'}")
        print(f"user:    {user_config_dir() / 'config.json'}")
        return 0

    if action == "presets":
        for preset_id, preset in CONFIG_PRESETS.items():
            bar_h = preset["config"]["bar"]["height"]
            gap = preset["theme"]["metrics"]["gap"]
            radius = preset["theme"]["metrics"]["radiusMd"]
            font_md = preset["theme"]["typography"]["sizeMd"]
            print(
                f"{preset_id:<12} bar={bar_h}px  gap={gap:<2}px  "
                f"radius={radius}px  font={font_md}px  {preset['description']}"
            )
        return 0

    if action == "preset":
        if len(args) < 2:
            print("Usage: veyra config preset <compact|balanced|spacious>", file=sys.stderr)
            return 1
        preset_name = args[1]
        preset = CONFIG_PRESETS.get(preset_name)
        if not preset:
            available = ", ".join(CONFIG_PRESETS)
            print(f"Unknown config preset: {preset_name} (available: {available})", file=sys.stderr)
            return 1
        cfg_existing = load_user_override("config.json")
        cfg_updated = deep_merge(cfg_existing, preset["config"])
        cfg_target = user_config_dir() / "config.json"
        atomic_write_json(cfg_target, cfg_updated)

        theme_existing = load_user_override("theme.json")
        theme_updated = deep_merge(theme_existing, preset["theme"])
        theme_target = user_config_dir() / "theme.json"
        atomic_write_json(theme_target, theme_updated)

        sync_theme_files()
        print(f"Applied layout preset '{preset_name}' to {cfg_target} and {theme_target}")
        return 0

    if action == "set":
        if len(args) < 3:
            print("Usage: veyra config set <dot.key> <value>", file=sys.stderr)
            return 1
        key = args[1]
        value = parse_typed_value(args[2])
        if key in ("startup.enabled","notifications.blocked"):
            try:
                value = json.loads(args[2])
                if not isinstance(value,list) or not all(isinstance(x,str) for x in value):
                    raise ValueError
            except ValueError:
                return 1
        existing = load_user_override("config.json")
        try:
            updated = set_nested_key(existing, key, value)
        except ValueError as exc:
            print(str(exc), file=sys.stderr)
            return 1
        target = user_config_dir() / "config.json"
        atomic_write_json(target, updated)
        if key.startswith(("input.", "desktop.", "accessibility.cursor")):
            sync_input_settings()
        print(f"Set {key} = {value!r} in {target}")
        return 0

    if action == "reset":
        target = user_config_dir() / "config.json"
        if target.exists():
            target.unlink()
        sync_input_settings()
        print(f"Reset config overrides ({target})")
        return 0

    print(
        "Usage: veyra config [show | path | presets | preset <name> | "
        "set <dot.key> <value> | reset]",
        file=sys.stderr,
    )
    return 1
