from __future__ import annotations

import os
import shutil
import subprocess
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


def require_running(space: dict[str, Any]) -> None:
    if space.get("status") != "running":
        raise SpaceError(f"Space '{space['name']}' is not running (run 'veyra space start {space['name']}').")


def exec_in_space(
    name: str,
    command: list[str],
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    if not command:
        raise SpaceValidationError("No command provided for exec.")

    env = build_space_env(space)
    if dry_run:
        return {
            "space": space["name"],
            "wayland_display": space["wayland_display"],
            "command": list(command),
            "env": scoped_env_summary(space),
            "dry_run": True,
        }

    require_running(space)
    proc = subprocess.run(command, env=env, check=False)
    return {
        "space": space["name"],
        "wayland_display": space["wayland_display"],
        "command": list(command),
        "returncode": proc.returncode,
        "dry_run": False,
    }


def screenshot_space(
    name: str,
    output_path: str | None = None,
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    if output_path:
        target = Path(output_path)
    else:
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        target = Path(space["runtime_dir"]) / f"screenshot-{stamp}.png"

    command = ["grim", str(target)]
    if dry_run:
        return {
            "space": space["name"],
            "wayland_display": space["wayland_display"],
            "output": str(target),
            "command": command,
            "env": scoped_env_summary(space),
            "dry_run": True,
        }

    require_running(space)
    if not shutil.which("grim"):
        raise SpaceDependencyError("grim not found in PATH (install grim).")

    target.parent.mkdir(parents=True, exist_ok=True)
    proc = subprocess.run(command, env=build_space_env(space), check=False)
    return {
        "space": space["name"],
        "wayland_display": space["wayland_display"],
        "output": str(target),
        "command": command,
        "returncode": proc.returncode,
        "dry_run": False,
    }


def build_input_command(action: str, args: list[str]) -> list[str]:
    if action == "type":
        if not args:
            raise SpaceValidationError("Input 'type' requires text.")
        text = " ".join(args)
        cmd = ["wtype", "-s", "250", "-d", "10"]
        cmd.extend(["--", text] if text.startswith("-") else [text, "-s", "80"])
        return cmd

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
            x = int(args[0])
            y = int(args[1])
        except ValueError as exc:
            raise SpaceValidationError("Input 'move' coordinates must be integers.") from exc
        return ["swaymsg", "seat", "seat0", "cursor", "set", str(x), str(y)]

    if action == "click":
        button = args[0].lower() if args else "left"
        if button not in CLICK_BUTTON_CODES:
            raise SpaceValidationError(
                f"Unsupported mouse button '{button}' (expected left, right, or middle)."
            )
        code = CLICK_BUTTON_CODES[button]
        return ["swaymsg", f"seat seat0 cursor press {code}; seat seat0 cursor release {code}"]

    raise SpaceValidationError(f"Unsupported input action '{action}' (expected type, key, move, or click).")


def input_space(
    name: str,
    action: str,
    args: list[str],
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    command = build_input_command(action, args)
    tool = command[0]
    if not dry_run and not shutil.which(tool):
        raise SpaceDependencyError(f"{tool} is required for {action} input.")

    if dry_run:
        return {
            "space": space["name"],
            "wayland_display": space["wayland_display"],
            "action": action,
            "tool": tool,
            "command": command,
            "env": scoped_env_summary(space),
            "dry_run": True,
        }

    require_running(space)
    if tool == "swaymsg" and not space.get("sway_socket"):
        raise SpaceError("Restart the space to enable private pointer input.")
    proc = subprocess.run(command, env=build_space_env(space), check=False)
    return {
        "space": space["name"],
        "wayland_display": space["wayland_display"],
        "action": action,
        "tool": tool,
        "command": command,
        "returncode": proc.returncode,
        "dry_run": False,
    }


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
    if dry_run:
        plan: dict[str, Any] = {
            "space": space["name"],
            "wayland_display": space["wayland_display"],
            "mode": mode,
            "command": command,
            "env": scoped_env_summary(space),
            "dry_run": True,
        }
        if mode == "set":
            plan["text"] = text
        return plan

    require_running(space)
    binary = command[0]
    if not shutil.which(binary):
        raise SpaceDependencyError(f"{binary} not found in PATH (install wl-clipboard).")

    env = build_space_env(space)
    clipboard_path = Path(space["clipboard_file"])

    if mode == "get":
        proc = subprocess.run(
            command,
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )
        content = proc.stdout if proc.returncode == 0 else ""
        return {
            "space": space["name"],
            "wayland_display": space["wayland_display"],
            "mode": "get",
            "text": content,
            "returncode": proc.returncode,
            "dry_run": False,
        }

    proc = subprocess.run(
        command,
        env=env,
        input=text,
        text=True,
        check=False,
    )
    if proc.returncode == 0:
        clipboard_path.parent.mkdir(parents=True, exist_ok=True)
        clipboard_path.write_text(text or "", encoding="utf-8")
    return {
        "space": space["name"],
        "wayland_display": space["wayland_display"],
        "mode": "set",
        "text": text,
        "returncode": proc.returncode,
        "dry_run": False,
    }


def detect_vnc_viewer(*, dry_run: bool) -> str:
    if dry_run or shutil.which("vncviewer"):
        return "vncviewer"
    raise SpaceDependencyError("Install tigervnc for local viewing.")


def attach_space(
    name: str,
    fullscreen: bool = False,
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    viewer = detect_vnc_viewer(dry_run=dry_run)
    command = [viewer, "-SendClipboard=0", "-AcceptClipboard=0", "-SendPrimary=0", "-SetPrimary=0"]
    if fullscreen:
        command.append("-FullScreen")
    command.append(str(space["vnc_socket"]))

    if dry_run:
        return {
            "space": space["name"],
            "viewer": viewer,
            "fullscreen": fullscreen,
            "vnc_socket": space["vnc_socket"],
            "vnc_port": space["vnc_port"],
            "command": command,
            "dry_run": True,
        }

    require_running(space)
    if not Path(space["vnc_socket"]).is_socket():
        raise SpaceError("No private VNC socket. Restart the space.")
    proc = subprocess.run(command, env=dict(os.environ), check=False)
    return {
        "space": space["name"],
        "viewer": viewer,
        "fullscreen": fullscreen,
        "vnc_socket": space["vnc_socket"],
        "vnc_port": space["vnc_port"],
        "command": command,
        "returncode": proc.returncode,
        "dry_run": False,
    }
