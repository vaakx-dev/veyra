from __future__ import annotations

import json
import shlex
import sys
from typing import Any, Callable

from cli.paths import format_command, split_dry_run
from cli.snapshot import create_snapshot
from spaces import bridge as space_bridge
from spaces import manager as space_manager


def format_env_prefix(env: dict[str, str]) -> str:
    return " ".join(f"{key}={shlex.quote(value)}" for key, value in env.items())


def parse_int_option(flag: str, raw: str) -> int:
    try:
        return int(raw)
    except ValueError as exc:
        raise space_manager.SpaceValidationError(f"{flag} expects an integer, got '{raw}'.") from exc


def _parse_args(
    tokens: list[str],
    usage: str,
    *,
    flags: tuple[str, ...] = (),
    options: tuple[str, ...] = (),
    min_pos: int = 1,
    max_pos: int | None = 1,
) -> tuple[list[str], dict[str, Any]] | None:
    parsed: dict[str, Any] = {name: False for name in flags}
    positionals: list[str] = []
    idx = 0
    while idx < len(tokens):
        token = tokens[idx]
        if token in flags:
            parsed[token] = True
            idx += 1
        elif token in options:
            if idx + 1 >= len(tokens):
                print(f"Missing value for {token}", file=sys.stderr)
                return None
            parsed[token] = tokens[idx + 1]
            idx += 2
        elif token.startswith("-"):
            print(f"Unknown option: {token}", file=sys.stderr)
            return None
        else:
            positionals.append(token)
            idx += 1
    if len(positionals) < min_pos or (max_pos is not None and len(positionals) > max_pos):
        print(usage, file=sys.stderr)
        return None
    return positionals, parsed


def _format_plan(entry: dict[str, Any]) -> str:
    return f"{format_env_prefix(entry['env'])} {format_command(entry['command'])}"


def _print_start_plan(plan: dict[str, Any]) -> None:
    print(_format_plan(plan["compositor"]))
    print(_format_plan(plan["wayvnc"]))


def _finish_bridge(result: dict[str, Any], dry_run: bool) -> int:
    if dry_run:
        print(_format_plan(result))
        return 0
    return int(result.get("returncode", 0))


def _space_list(rest: list[str]) -> int:
    as_json = False
    for token in rest:
        if token == "--json":
            as_json = True
        else:
            print(f"Unknown option: {token}", file=sys.stderr)
            return 1
    spaces = space_manager.list_spaces()
    if as_json:
        print(json.dumps(spaces, indent=2))
        return 0
    if not spaces:
        print("No spaces defined.")
        return 0
    for item in spaces:
        res_str = f"{item.get('width', 0)}x{item.get('height', 0)}"
        pid_str = str(item["pid"]) if item.get("pid") else "-"
        print(
            f"{item['name']:<16} {item.get('status', 'stopped'):<9} "
            f"{item.get('wayland_display', ''):<28} {res_str:<11} pid={pid_str}"
        )
    return 0


def _space_create(rest: list[str]) -> int:
    parsed = _parse_args(
        rest,
        "Usage: veyra space create <name> [--width W] [--height H] [--start] [--dry-run]",
        flags=("--start", "--dry-run"),
        options=("--width", "--height"),
    )
    if parsed is None:
        return 1
    positionals, opts = parsed
    width = parse_int_option("--width", opts["--width"]) if "--width" in opts else space_manager.DEFAULT_WIDTH
    height = parse_int_option("--height", opts["--height"]) if "--height" in opts else space_manager.DEFAULT_HEIGHT
    dry_run = opts["--dry-run"]
    result = space_manager.create_space(
        positionals[0], width=width, height=height, start=opts["--start"], dry_run=dry_run
    )
    space = result["space"]
    if dry_run:
        print(
            f"[dry-run] create space '{space['name']}' "
            f"({space['wayland_display']}, {space['width']}x{space['height']})"
        )
        if "start_plan" in result:
            _print_start_plan(result["start_plan"])
        return 0
    print(
        f"Created space '{space['name']}' "
        f"({space['wayland_display']}, {space['width']}x{space['height']}, status={space['status']})"
    )
    return 0


def _space_start(rest: list[str]) -> int:
    parsed = _parse_args(
        rest,
        "Usage: veyra space start <name> [--snapshot] [--dry-run]",
        flags=("--snapshot", "--dry-run"),
    )
    if parsed is None:
        return 1
    (space_name,), opts = parsed
    take_snapshot, dry_run = opts["--snapshot"], opts["--dry-run"]
    if dry_run:
        result = space_manager.start_space(space_name, dry_run=True)
        if take_snapshot:
            rc = create_snapshot(f"veyra-space:{space_name}", config_name="root", dry_run=True)
            if rc != 0:
                return rc
        _print_start_plan(result)
        return 0
    if take_snapshot:
        space_manager.get_space(space_name)
        rc = create_snapshot(f"veyra-space:{space_name}", config_name="root", dry_run=False)
        if rc != 0:
            return rc
    result = space_manager.start_space(space_name, dry_run=False)
    space = result["space"]
    state_label = "already running" if result.get("already_running") else "started"
    print(f"Space '{space['name']}' {state_label} (pid={space['pid']}, WAYLAND_DISPLAY={space['wayland_display']})")
    return 0


def _space_stop(rest: list[str]) -> int:
    parsed = _parse_args(rest, "Usage: veyra space stop <name> [--dry-run]", flags=("--dry-run",))
    if parsed is None:
        return 1
    (name,), opts = parsed
    dry_run = opts["--dry-run"]
    result = space_manager.stop_space(name, dry_run=dry_run)
    space = result["space"]
    if dry_run:
        print(f"[dry-run] stop space '{space['name']}' (pids={result['pids']})")
        return 0
    print(f"Stopped space '{space['name']}'.")
    return 0


def _space_destroy(rest: list[str]) -> int:
    parsed = _parse_args(
        rest,
        "Usage: veyra space destroy <name> [--force] [--dry-run]",
        flags=("--force", "--dry-run"),
    )
    if parsed is None:
        return 1
    (name,), opts = parsed
    dry_run = opts["--dry-run"]
    result = space_manager.destroy_space(name, force=opts["--force"], dry_run=dry_run)
    if dry_run:
        print(f"[dry-run] destroy space '{result['space']['name']}' ({result['state_path']})")
        return 0
    print(f"Destroyed space '{result['name']}'.")
    return 0


def _space_attach(rest: list[str]) -> int:
    parsed = _parse_args(
        rest,
        "Usage: veyra space attach <name> [--fullscreen] [--dry-run]",
        flags=("--fullscreen", "--dry-run"),
    )
    if parsed is None:
        return 1
    (name,), opts = parsed
    dry_run = opts["--dry-run"]
    result = space_bridge.attach_space(name, fullscreen=opts["--fullscreen"], dry_run=dry_run)
    if dry_run:
        print(format_command(result["command"]))
        return 0
    return int(result.get("returncode", 0))


def _space_exec(rest: list[str]) -> int:
    usage = "Usage: veyra space exec <name> -- <cmd...> [--dry-run]"
    if "--" in rest:
        sep = rest.index("--")
        head, dry_run = split_dry_run(rest[:sep])
        tail = list(rest[sep + 1 :])
        if tail and tail[-1] == "--dry-run":
            dry_run = True
            tail = tail[:-1]
        if len(head) != 1 or not tail:
            print(usage, file=sys.stderr)
            return 1
        name, cmd = head[0], tail
    else:
        remaining, dry_run = split_dry_run(rest)
        if len(remaining) < 2:
            print(usage, file=sys.stderr)
            return 1
        name, cmd = remaining[0], remaining[1:]
    return _finish_bridge(space_bridge.exec_in_space(name, cmd, dry_run=dry_run), dry_run)


def _space_screenshot(rest: list[str]) -> int:
    parsed = _parse_args(
        rest,
        "Usage: veyra space screenshot <name> [output] [--dry-run]",
        flags=("--dry-run",),
        min_pos=1,
        max_pos=2,
    )
    if parsed is None:
        return 1
    positionals, opts = parsed
    dry_run = opts["--dry-run"]
    output = positionals[1] if len(positionals) == 2 else None
    result = space_bridge.screenshot_space(positionals[0], output_path=output, dry_run=dry_run)
    if not dry_run and result.get("returncode", 0) == 0:
        print(result["output"])
    return _finish_bridge(result, dry_run)


def _space_input(rest: list[str]) -> int:
    remaining, dry_run = split_dry_run(rest)
    if len(remaining) < 2:
        print("Usage: veyra space input <name> <type|key|move|click> [args...] [--dry-run]", file=sys.stderr)
        return 1
    result = space_bridge.input_space(remaining[0], remaining[1], remaining[2:], dry_run=dry_run)
    return _finish_bridge(result, dry_run)


def _space_clipboard(rest: list[str]) -> int:
    remaining, dry_run = split_dry_run(rest)
    if len(remaining) < 2:
        print("Usage: veyra space clipboard <name> <get|set> [text] [--dry-run]", file=sys.stderr)
        return 1
    name, mode = remaining[0], remaining[1]
    text = " ".join(remaining[2:]) if len(remaining) > 2 else None
    result = space_bridge.clipboard_space(name, mode, text=text, dry_run=dry_run)
    if not dry_run and mode == "get" and result.get("text"):
        sys.stdout.write(result["text"])
    return _finish_bridge(result, dry_run)


_SPACE_ACTIONS: dict[str, Callable[[list[str]], int]] = {
    "list": _space_list,
    "create": _space_create,
    "start": _space_start,
    "stop": _space_stop,
    "destroy": _space_destroy,
    "attach": _space_attach,
    "exec": _space_exec,
    "screenshot": _space_screenshot,
    "input": _space_input,
    "clipboard": _space_clipboard,
}


def cmd_space(args: list[str]) -> int:
    action = args[0] if args else "list"
    rest = args[1:] if args else []
    handler = _SPACE_ACTIONS.get(action)
    if handler is None:
        print(
            "Usage: veyra space [list [--json] | create <name> [--width W] [--height H] [--start] | "
            "start <name> [--snapshot] | stop <name> | destroy <name> [--force] | attach <name> [--fullscreen] | "
            "exec <name> -- <cmd...> | screenshot <name> [output] | "
            "input <name> <type|key|move|click> [args...] | clipboard <name> <get|set> [text]]",
            file=sys.stderr,
        )
        return 1
    try:
        return handler(rest)
    except space_manager.SpaceError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
