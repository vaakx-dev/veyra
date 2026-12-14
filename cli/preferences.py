from __future__ import annotations

import json
import subprocess
import sys

from cli.desktop import bindings, change_shortcut
from cli.preferences_hardware import (
    PROFILE_BUS,
    PROFILE_PATH,
    capabilities as _capabilities,
    charge_limit as _charge_limit,
    inputs,
    play_feedback,
    thresholds,
)
from cli.preferences_network import (
    NM_FIELDS,
    change_network as _change_network,
    network as _network,
    profiles,
)
from cli.preferences_system import (
    SCHEMAS,
    read_schema,
    system_change as _system_change,
)
from cli.process import read, run


def charge_limit(battery: str, value: str) -> None:
    _charge_limit(battery, value, get_thresholds=thresholds, run_cmd=run)


def network(uuid: str) -> dict[str, str]:
    return _network(uuid, list_profiles=profiles, run_cmd=run)


def change_network(uuid: str, key: str, value: str) -> None:
    _change_network(uuid, key, value, list_profiles=profiles, run_cmd=run)


def capabilities() -> dict:
    return _capabilities(get_thresholds=thresholds, list_profiles=profiles, get_schema=read_schema)


def system_change(key: str, value: str) -> None:
    _system_change(key, value, run_cmd=run)


ACTIONS = {
    "inspect": capabilities,
    "network": network,
    "modify": change_network,
    "system": system_change,
    "limit": charge_limit,
    "shortcut": change_shortcut,
    "bindings": bindings,
    "sound": play_feedback,
}


def cmd_preferences(args: list[str]) -> int:
    if not args or args[0] not in ACTIONS:
        print("Unknown setting", file=sys.stderr)
        return 1
    try:
        result = ACTIONS[args[0]](*args[1:])
    except ValueError as exc:
        print(exc, file=sys.stderr)
        return 1
    except (OSError, subprocess.SubprocessError, TypeError, StopIteration):
        print("Couldn’t apply this setting. Check permissions and device availability.", file=sys.stderr)
        return 1
    print(json.dumps(result))
    return 0
