from __future__ import annotations

import json
import sys
from collections.abc import Callable
from pathlib import Path
from typing import Any

from cli.paths import (
    DEFAULT_CONFIG_DIR,
    atomic_write_json,
    deep_merge,
    load_resolved,
    load_user_override,
    parse_typed_value,
    set_nested_key,
    user_config_dir,
)


def merge_override(filename: str, patch: dict[str, Any]) -> Path:
    existing = load_user_override(filename)
    updated = deep_merge(existing, patch)
    target = user_config_dir() / filename
    atomic_write_json(target, updated)
    return target


def cmd_show(filename: str) -> int:
    print(json.dumps(load_resolved(filename), indent=2))
    return 0


def cmd_path(filename: str) -> int:
    print(f"default: {DEFAULT_CONFIG_DIR / filename}")
    print(f"user:    {user_config_dir() / filename}")
    return 0


def cmd_set(
    command: str,
    filename: str,
    args: list[str],
    *,
    parse_value: Callable[[str, str], Any] | None = None,
    on_set: Callable[[str], None] | None = None,
) -> int:
    if len(args) < 3:
        print(f"Usage: veyra {command} set <dot.key> <value>", file=sys.stderr)
        return 1
    key = args[1]
    if parse_value is not None:
        try:
            value = parse_value(key, args[2])
        except ValueError:
            return 1
    else:
        value = parse_typed_value(args[2])
    existing = load_user_override(filename)
    try:
        updated = set_nested_key(existing, key, value)
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    target = user_config_dir() / filename
    atomic_write_json(target, updated)
    if on_set is not None:
        on_set(key)
    print(f"Set {key} = {value!r} in {target}")
    return 0


def cmd_reset(
    command: str,
    filename: str,
    *,
    on_reset: Callable[[], None] | None = None,
) -> int:
    target = user_config_dir() / filename
    if target.exists():
        target.unlink()
    if on_reset is not None:
        on_reset()
    print(f"Reset {command} overrides ({target})")
    return 0


def dispatch_settings_cli(
    command: str,
    filename: str,
    args: list[str],
    *,
    presets_loader: Callable[[], dict[str, dict[str, Any]]],
    format_preset: Callable[[str, dict[str, Any]], str],
    apply_preset: Callable[[str, dict[str, Any]], None],
    preset_usage: str,
    unknown_preset_label: str,
    usage_text: str,
    parse_value: Callable[[str, str], Any] | None = None,
    on_set: Callable[[str], None] | None = None,
    on_reset: Callable[[], None] | None = None,
    extra_actions: dict[str, Callable[[list[str]], int]] | None = None,
) -> int:
    action = args[0] if args else "show"

    if action == "show":
        return cmd_show(filename)
    if action == "path":
        return cmd_path(filename)
    if action == "presets":
        for preset_id, preset in presets_loader().items():
            print(format_preset(preset_id, preset))
        return 0
    if action == "preset":
        if len(args) < 2:
            print(preset_usage, file=sys.stderr)
            return 1
        presets = presets_loader()
        preset_name = args[1]
        preset = presets.get(preset_name)
        if not preset:
            available = ", ".join(presets)
            print(f"{unknown_preset_label}: {preset_name} (available: {available})", file=sys.stderr)
            return 1
        apply_preset(preset_name, preset)
        return 0
    if action == "set":
        return cmd_set(command, filename, args, parse_value=parse_value, on_set=on_set)
    if action == "reset":
        return cmd_reset(command, filename, on_reset=on_reset)
    if extra_actions and action in extra_actions:
        return extra_actions[action](args[1:])

    print(usage_text, file=sys.stderr)
    return 1
