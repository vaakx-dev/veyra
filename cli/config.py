from __future__ import annotations

import json
from typing import Any

from cli.desktop import sync_input_settings
from cli.paths import parse_typed_value
from cli.settings_cli import dispatch_settings_cli, merge_override
from cli.theme import sync_theme_files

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


def _format_config_preset(preset_id: str, preset: dict[str, Any]) -> str:
    bar_h = preset["config"]["bar"]["height"]
    gap = preset["theme"]["metrics"]["gap"]
    radius = preset["theme"]["metrics"]["radiusMd"]
    font_md = preset["theme"]["typography"]["sizeMd"]
    return (
        f"{preset_id:<12} bar={bar_h}px  gap={gap:<2}px  "
        f"radius={radius}px  font={font_md}px  {preset['description']}"
    )


def _apply_config_preset(preset_name: str, preset: dict[str, Any]) -> None:
    cfg_target = merge_override("config.json", preset["config"])
    theme_target = merge_override("theme.json", preset["theme"])
    sync_theme_files()
    print(f"Applied layout preset '{preset_name}' to {cfg_target} and {theme_target}")


def _parse_config_value(key: str, raw: str) -> Any:
    if key in ("startup.enabled", "notifications.blocked"):
        value = json.loads(raw)
        if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
            raise ValueError
        return value
    return parse_typed_value(raw)


def _on_config_set(key: str) -> None:
    if key.startswith(("input.", "desktop.", "accessibility.cursor")):
        sync_input_settings()


def cmd_config(args: list[str]) -> int:
    return dispatch_settings_cli(
        "config",
        "config.json",
        args,
        presets_loader=lambda: CONFIG_PRESETS,
        format_preset=_format_config_preset,
        apply_preset=_apply_config_preset,
        preset_usage="Usage: veyra config preset <compact|balanced|spacious>",
        unknown_preset_label="Unknown config preset",
        usage_text=(
            "Usage: veyra config [show | path | presets | preset <name> | "
            "set <dot.key> <value> | reset]"
        ),
        parse_value=_parse_config_value,
        on_set=_on_config_set,
        on_reset=sync_input_settings,
    )
