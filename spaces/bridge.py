from __future__ import annotations

import os
import shutil
import subprocess
from collections.abc import Callable
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from spaces.state import (
    SpaceDependencyError,
    SpaceError,
    SpaceValidationError,
    get_space,
    isolated_environment,
)

CLICK_BUTTON_CODES: dict[str, str] = {
    "left": "button1",
    "right": "button3",
    "middle": "button2",
}


def scoped_env_summary(space: dict[str, Any]) -> dict[str, str]:
    return {
        "WAYLAND_DISPLAY": str(space["wayland_display"]),
        "GDK_BACKEND": "wayland",
        "QT_QPA_PLATFORM": "wayland",
        "SDL_VIDEODRIVER": "wayland",
        "MOZ_ENABLE_WAYLAND": "1",
        "XDG_SESSION_DESKTOP": "veyra-space",
        "VEYRA_SPACE": str(space["name"]),
    }


def build_space_env(
    space: dict[str, Any],
    base_env: dict[str, str] | None = None,
) -> dict[str, str]:
    env = isolated_environment(base_env)
    env.update(scoped_env_summary(space))
    if space.get("sway_socket"):
        env["SWAYSOCK"] = space["sway_socket"]
        env["XDG_RUNTIME_DIR"] = space["runtime_dir"]
    if space.get("clipboard_file"):
        env["VEYRA_SPACE_CLIPBOARD"] = str(space["clipboard_file"])
    return env


def require_running(space: dict[str, Any]) -> None:
    if space.get("status") != "running":
        raise SpaceError(f"Space '{space['name']}' is not running (run 'veyra space start {space['name']}').")


def _run_space_command(
    space: dict[str, Any],
    command: list[str],
    *,
    dry_run: bool,
    fields: dict[str, Any] | None = None,
    scoped: bool = True,
    require_binary: tuple[str, str] | None = None,
    before_run: Callable[[], None] | None = None,
    include_command_live: bool = True,
    **run_kwargs: Any,
) -> tuple[dict[str, Any], subprocess.CompletedProcess[Any] | None]:
    result: dict[str, Any] = {"space": space["name"]}
    if scoped:
        result["wayland_display"] = space["wayland_display"]
    if fields:
        result.update(fields)
    if dry_run:
        result["command"] = list(command)
        if scoped:
            result["env"] = scoped_env_summary(space)
        result["dry_run"] = True
        return result, None

    require_running(space)
    if require_binary and not shutil.which(require_binary[0]):
        raise SpaceDependencyError(require_binary[1])
    if before_run:
        before_run()
    env = build_space_env(space) if scoped else dict(os.environ)
    proc = subprocess.run(command, env=env, check=False, **run_kwargs)
    if include_command_live:
        result["command"] = list(command)
    result["returncode"] = proc.returncode
    result["dry_run"] = False
    return result, proc


def exec_in_space(name: str, command: list[str], dry_run: bool = False) -> dict[str, Any]:
    space = get_space(name)
    if not command:
        raise SpaceValidationError("No command provided for exec.")
    result, _ = _run_space_command(space, command, dry_run=dry_run)
    return result


def screenshot_space(
    name: str,
    output_path: str | None = None,
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    target = Path(output_path) if output_path else Path(space["runtime_dir"]) / f"screenshot-{stamp}.png"
    result, _ = _run_space_command(
        space,
        ["grim", str(target)],
        dry_run=dry_run,
        fields={"output": str(target)},
        require_binary=("grim", "grim not found in PATH (install grim)."),
        before_run=lambda: target.parent.mkdir(parents=True, exist_ok=True),
    )
    return result


def build_input_command(action: str, args: list[str]) -> list[str]:
    if action == "type":
        if not args:
            raise SpaceValidationError("Input 'type' requires text.")
        text = " ".join(args)
        suffix = ["--", text] if text.startswith("-") else [text, "-s", "80"]
        return ["wtype", "-s", "250", "-d", "10", *suffix]

    if action == "key":
        if not args:
            raise SpaceValidationError("Input 'key' requires at least one key name.")
        cmd = ["wtype", "-s", "250"]
        for mod in args[:-1]:
            cmd.extend(["-M", mod])
        cmd.extend(["-k", args[-1]])
        for mod in reversed(args[:-1]):
            cmd.extend(["-m", mod])
        cmd.extend(["-s", "80"])
        return cmd

    if action == "move":
        if len(args) != 2:
            raise SpaceValidationError("Input 'move' requires <x> <y> integer coordinates.")
        try:
            x, y = int(args[0]), int(args[1])
        except ValueError as exc:
            raise SpaceValidationError("Input 'move' coordinates must be integers.") from exc
        return ["swaymsg", "seat", "seat0", "cursor", "set", str(x), str(y)]

    if action == "click":
        button = args[0].lower() if args else "left"
        code = CLICK_BUTTON_CODES.get(button)
        if not code:
            raise SpaceValidationError(
                f"Unsupported mouse button '{button}' (expected left, right, or middle)."
            )
        return ["swaymsg", f"seat seat0 cursor press {code}; seat seat0 cursor release {code}"]

    raise SpaceValidationError(f"Unsupported input action '{action}' (expected type, key, move, or click).")


def input_space(name: str, action: str, args: list[str], dry_run: bool = False) -> dict[str, Any]:
    space = get_space(name)
    command = build_input_command(action, args)
    tool = command[0]

    def check_sway_socket() -> None:
        if tool == "swaymsg" and not space.get("sway_socket"):
            raise SpaceError("Restart the space to enable private pointer input.")

    result, _ = _run_space_command(
        space,
        command,
        dry_run=dry_run,
        fields={"action": action, "tool": tool},
        require_binary=(tool, f"{tool} is required for {action} input."),
        before_run=check_sway_socket,
    )
    return result


def clipboard_space(
    name: str,
    mode: str,
    text: str | None = None,
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    if mode not in ("get", "set"):
        raise SpaceValidationError(f"Unsupported clipboard mode '{mode}' (expected get or set).")
    if mode == "set" and text is None:
        raise SpaceValidationError("Clipboard 'set' requires text.")

    command = ["wl-paste", "--no-newline"] if mode == "get" else ["wl-copy"]
    fields: dict[str, Any] = {"mode": mode}
    if mode == "set":
        fields["text"] = text
    run_kwargs: dict[str, Any] = {"capture_output": True, "text": True} if mode == "get" else {"input": text, "text": True}

    result, proc = _run_space_command(
        space,
        command,
        dry_run=dry_run,
        fields=fields,
        require_binary=(command[0], f"{command[0]} not found in PATH (install wl-clipboard)."),
        include_command_live=False,
        **run_kwargs,
    )
    if proc is None:
        return result
    if mode == "get":
        result["text"] = proc.stdout if proc.returncode == 0 else ""
    elif proc.returncode == 0:
        clipboard_path = Path(space["clipboard_file"])
        clipboard_path.parent.mkdir(parents=True, exist_ok=True)
        clipboard_path.write_text(text or "", encoding="utf-8")
    return result


def detect_vnc_viewer(*, dry_run: bool) -> str:
    if dry_run or shutil.which("vncviewer"):
        return "vncviewer"
    raise SpaceDependencyError("Install tigervnc for local viewing.")


def attach_space(name: str, fullscreen: bool = False, dry_run: bool = False) -> dict[str, Any]:
    space = get_space(name)
    viewer = detect_vnc_viewer(dry_run=dry_run)
    command = [viewer, "-SendClipboard=0", "-AcceptClipboard=0", "-SendPrimary=0", "-SetPrimary=0"]
    if fullscreen:
        command.append("-FullScreen")
    command.append(str(space["vnc_socket"]))

    def check_vnc_socket() -> None:
        if not Path(space["vnc_socket"]).is_socket():
            raise SpaceError("No private VNC socket. Restart the space.")

    result, _ = _run_space_command(
        space,
        command,
        dry_run=dry_run,
        scoped=False,
        fields={
            "viewer": viewer,
            "fullscreen": fullscreen,
            "vnc_socket": space["vnc_socket"],
            "vnc_port": space["vnc_port"],
        },
        before_run=check_vnc_socket,
    )
    return result
