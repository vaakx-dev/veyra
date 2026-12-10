from __future__ import annotations

import json
import shlex
import sys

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


def cmd_space(args: list[str]) -> int:
    action = args[0] if args else "list"
    rest = args[1:] if args else []

    try:
        if action == "list":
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

        if action == "create":
            width = space_manager.DEFAULT_WIDTH
            height = space_manager.DEFAULT_HEIGHT
            start = False
            dry_run = False
            positionals: list[str] = []
            idx = 0
            while idx < len(rest):
                token = rest[idx]
                if token == "--width":
                    if idx + 1 >= len(rest):
                        print("Missing value for --width", file=sys.stderr)
                        return 1
                    width = parse_int_option("--width", rest[idx + 1])
                    idx += 2
                elif token == "--height":
                    if idx + 1 >= len(rest):
                        print("Missing value for --height", file=sys.stderr)
                        return 1
                    height = parse_int_option("--height", rest[idx + 1])
                    idx += 2
                elif token == "--start":
                    start = True
                    idx += 1
                elif token == "--dry-run":
                    dry_run = True
                    idx += 1
                elif token.startswith("-"):
                    print(f"Unknown option: {token}", file=sys.stderr)
                    return 1
                else:
                    positionals.append(token)
                    idx += 1
            if len(positionals) != 1:
                print(
                    "Usage: veyra space create <name> [--width W] [--height H] [--start] [--dry-run]",
                    file=sys.stderr,
                )
                return 1
            result = space_manager.create_space(
                positionals[0],
                width=width,
                height=height,
                start=start,
                dry_run=dry_run,
            )
            space = result["space"]
            if dry_run:
                print(
                    f"[dry-run] create space '{space['name']}' "
                    f"({space['wayland_display']}, {space['width']}x{space['height']})"
                )
                if "start_plan" in result:
                    comp = result["start_plan"]["compositor"]
                    vnc = result["start_plan"]["wayvnc"]
                    print(f"{format_env_prefix(comp['env'])} {format_command(comp['command'])}")
                    print(f"{format_env_prefix(vnc['env'])} {format_command(vnc['command'])}")
                return 0
            print(
                f"Created space '{space['name']}' "
                f"({space['wayland_display']}, {space['width']}x{space['height']}, status={space['status']})"
            )
            return 0

        if action == "start":
            take_snapshot = False
            dry_run = False
            positionals = []
            for token in rest:
                if token == "--snapshot":
                    take_snapshot = True
                elif token == "--dry-run":
                    dry_run = True
                elif token.startswith("-"):
                    print(f"Unknown option: {token}", file=sys.stderr)
                    return 1
                else:
                    positionals.append(token)
            if len(positionals) != 1:
                print("Usage: veyra space start <name> [--snapshot] [--dry-run]", file=sys.stderr)
                return 1
            space_name = positionals[0]
            if dry_run:
                result = space_manager.start_space(space_name, dry_run=True)
                if take_snapshot:
                    rc = create_snapshot(f"veyra-space:{space_name}", config_name="root", dry_run=True)
                    if rc != 0:
                        return rc
                comp = result["compositor"]
                vnc = result["wayvnc"]
                print(f"{format_env_prefix(comp['env'])} {format_command(comp['command'])}")
                print(f"{format_env_prefix(vnc['env'])} {format_command(vnc['command'])}")
                return 0
            if take_snapshot:
                space_manager.get_space(space_name)
                rc = create_snapshot(f"veyra-space:{space_name}", config_name="root", dry_run=False)
                if rc != 0:
                    return rc
            result = space_manager.start_space(space_name, dry_run=False)
            space = result["space"]
            state_label = "already running" if result.get("already_running") else "started"
            print(
                f"Space '{space['name']}' {state_label} "
                f"(pid={space['pid']}, WAYLAND_DISPLAY={space['wayland_display']})"
            )
            return 0

        if action == "stop":
            remaining, dry_run = split_dry_run(rest)
            if len(remaining) != 1 or remaining[0].startswith("-"):
                print("Usage: veyra space stop <name> [--dry-run]", file=sys.stderr)
                return 1
            result = space_manager.stop_space(remaining[0], dry_run=dry_run)
            space = result["space"]
            if dry_run:
                print(f"[dry-run] stop space '{space['name']}' (pids={result['pids']})")
                return 0
            print(f"Stopped space '{space['name']}'.")
            return 0

        if action == "destroy":
            force = False
            dry_run = False
            positionals = []
            for token in rest:
                if token == "--force":
                    force = True
                elif token == "--dry-run":
                    dry_run = True
                elif token.startswith("-"):
                    print(f"Unknown option: {token}", file=sys.stderr)
                    return 1
                else:
                    positionals.append(token)
            if len(positionals) != 1:
                print("Usage: veyra space destroy <name> [--force] [--dry-run]", file=sys.stderr)
                return 1
            result = space_manager.destroy_space(positionals[0], force=force, dry_run=dry_run)
            if dry_run:
                print(f"[dry-run] destroy space '{result['space']['name']}' ({result['state_path']})")
                return 0
            print(f"Destroyed space '{result['name']}'.")
            return 0

        if action == "attach":
            fullscreen = False
            dry_run = False
            positionals = []
            for token in rest:
                if token == "--fullscreen":
                    fullscreen = True
                elif token == "--dry-run":
                    dry_run = True
                elif token.startswith("-"):
                    print(f"Unknown option: {token}", file=sys.stderr)
                    return 1
                else:
                    positionals.append(token)
            if len(positionals) != 1:
                print("Usage: veyra space attach <name> [--fullscreen] [--dry-run]", file=sys.stderr)
                return 1
            result = space_bridge.attach_space(positionals[0], fullscreen=fullscreen, dry_run=dry_run)
            if dry_run:
                print(format_command(result["command"]))
                return 0
            return int(result.get("returncode", 0))

        if action == "exec":
            dry_run = False
            if "--" in rest:
                sep = rest.index("--")
                head = rest[:sep]
                tail = list(rest[sep + 1 :])
                head, head_dry = split_dry_run(head)
                dry_run = head_dry
                if tail and tail[-1] == "--dry-run":
                    dry_run = True
                    tail = tail[:-1]
                if len(head) != 1 or not tail:
                    print("Usage: veyra space exec <name> -- <cmd...> [--dry-run]", file=sys.stderr)
                    return 1
                name = head[0]
                cmd = tail
            else:
                remaining, dry_run = split_dry_run(rest)
                if len(remaining) < 2:
                    print("Usage: veyra space exec <name> -- <cmd...> [--dry-run]", file=sys.stderr)
                    return 1
                name = remaining[0]
                cmd = remaining[1:]
            result = space_bridge.exec_in_space(name, cmd, dry_run=dry_run)
            if dry_run:
                print(f"{format_env_prefix(result['env'])} {format_command(result['command'])}")
                return 0
            return int(result.get("returncode", 0))

        if action == "screenshot":
            remaining, dry_run = split_dry_run(rest)
            if not remaining or len(remaining) > 2 or any(tok.startswith("-") for tok in remaining):
                print("Usage: veyra space screenshot <name> [output] [--dry-run]", file=sys.stderr)
                return 1
            output = remaining[1] if len(remaining) == 2 else None
            result = space_bridge.screenshot_space(remaining[0], output_path=output, dry_run=dry_run)
            if dry_run:
                print(f"{format_env_prefix(result['env'])} {format_command(result['command'])}")
                return 0
            if result.get("returncode", 0) == 0:
                print(result["output"])
            return int(result.get("returncode", 0))

        if action == "input":
            remaining, dry_run = split_dry_run(rest)
            if len(remaining) < 2:
                print(
                    "Usage: veyra space input <name> <type|key|move|click> [args...] [--dry-run]",
                    file=sys.stderr,
                )
                return 1
            result = space_bridge.input_space(
                remaining[0],
                remaining[1],
                remaining[2:],
                dry_run=dry_run,
            )
            if dry_run:
                print(f"{format_env_prefix(result['env'])} {format_command(result['command'])}")
                return 0
            return int(result.get("returncode", 0))

        if action == "clipboard":
            remaining, dry_run = split_dry_run(rest)
            if len(remaining) < 2:
                print(
                    "Usage: veyra space clipboard <name> <get|set> [text] [--dry-run]",
                    file=sys.stderr,
                )
                return 1
            name = remaining[0]
            mode = remaining[1]
            text = " ".join(remaining[2:]) if len(remaining) > 2 else None
            result = space_bridge.clipboard_space(name, mode, text=text, dry_run=dry_run)
            if dry_run:
                print(f"{format_env_prefix(result['env'])} {format_command(result['command'])}")
                return 0
            if mode == "get" and result.get("text"):
                sys.stdout.write(result["text"])
            return int(result.get("returncode", 0))
    except space_manager.SpaceError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1

    print(
        "Usage: veyra space [list [--json] | create <name> [--width W] [--height H] [--start] | "
        "start <name> [--snapshot] | stop <name> | destroy <name> [--force] | attach <name> [--fullscreen] | "
        "exec <name> -- <cmd...> | screenshot <name> [output] | "
        "input <name> <type|key|move|click> [args...] | clipboard <name> <get|set> [text]]",
        file=sys.stderr,
    )
    return 1
