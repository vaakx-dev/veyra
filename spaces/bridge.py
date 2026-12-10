from __future__ import annotations

import os
import shutil
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from spaces.manager import (
    SpaceDependencyError,
    SpaceError,
    SpaceValidationError,
    get_space,
)

ISOLATION_STRIP_KEYS: tuple[str, ...] = (
    "DISPLAY",
    "NIRI_SOCKET",
    "HYPRLAND_INSTANCE_SIGNATURE",
    "SWAYSOCK",
    "I3SOCK",
)

CLICK_BUTTON_CODES: dict[str, str] = {
    "left": "0xC0",
    "right": "0xC1",
    "middle": "0xC2",
}


def build_space_env(
    space: dict[str, Any],
    base_env: dict[str, str] | None = None,
) -> dict[str, str]:
    env = dict(os.environ if base_env is None else base_env)
    for key in ISOLATION_STRIP_KEYS:
        env.pop(key, None)
    env["WAYLAND_DISPLAY"] = str(space["wayland_display"])
    env["GDK_BACKEND"] = "wayland"
    env["QT_QPA_PLATFORM"] = "wayland"
    env["SDL_VIDEODRIVER"] = "wayland"
    env["MOZ_ENABLE_WAYLAND"] = "1"
    env["XDG_SESSION_DESKTOP"] = "veyra-space"
    env["VEYRA_SPACE"] = str(space["name"])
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
        raise SpaceError(
            f"Space '{space['name']}' is not running (run 'veyra space start {space['name']}')."
        )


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


def detect_input_tool(candidates: tuple[str, ...], *, dry_run: bool) -> str:
    for tool in candidates:
        if shutil.which(tool):
            return tool
    if dry_run:
        return candidates[0]
    listed = ", ".join(candidates)
    raise SpaceDependencyError(f"No Wayland input tool found in PATH (install one of: {listed}).")


def build_input_command(action: str, args: list[str], *, dry_run: bool) -> tuple[str, list[str]]:
    if action == "type":
        if not args:
            raise SpaceValidationError("Input 'type' requires text.")
        text = " ".join(args)
        tool = detect_input_tool(("wtype", "ydotool"), dry_run=dry_run)
        if tool == "wtype":
            return tool, ["wtype", "--", text]
        return tool, ["ydotool", "type", "--", text]

    if action == "key":
        if not args:
            raise SpaceValidationError("Input 'key' requires at least one key name.")
        tool = detect_input_tool(("wtype", "wlrctl", "ydotool"), dry_run=dry_run)
        if tool == "wtype":
            cmd = ["wtype"]
            for mod in args[:-1]:
                cmd.extend(["-M", mod])
            cmd.extend(["-k", args[-1]])
            for mod in reversed(args[:-1]):
                cmd.extend(["-m", mod])
            return tool, cmd
        if tool == "wlrctl":
            return tool, ["wlrctl", "keyboard", "type", "+".join(args)]
        return tool, ["ydotool", "key", *args]

    if action == "move":
        if len(args) != 2:
            raise SpaceValidationError("Input 'move' requires <x> <y> integer coordinates.")
        try:
            x = int(args[0])
            y = int(args[1])
        except ValueError as exc:
            raise SpaceValidationError("Input 'move' coordinates must be integers.") from exc
        tool = detect_input_tool(("wlrctl", "ydotool"), dry_run=dry_run)
        if tool == "wlrctl":
            return tool, ["wlrctl", "pointer", "move", str(x), str(y)]
        return tool, ["ydotool", "mousemove", "--absolute", "-x", str(x), "-y", str(y)]

    if action == "click":
        button = args[0].lower() if args else "left"
        if button not in CLICK_BUTTON_CODES:
            raise SpaceValidationError(
                f"Unsupported mouse button '{button}' (expected left, right, or middle)."
            )
        tool = detect_input_tool(("wlrctl", "ydotool"), dry_run=dry_run)
        if tool == "wlrctl":
            return tool, ["wlrctl", "pointer", "click", button]
        return tool, ["ydotool", "click", CLICK_BUTTON_CODES[button]]

    raise SpaceValidationError(
        f"Unsupported input action '{action}' (expected type, key, move, or click)."
    )


def input_space(
    name: str,
    action: str,
    args: list[str],
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    tool, command = build_input_command(action, list(args), dry_run=dry_run)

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
    for viewer in ("wlvncc", "vncviewer"):
        if shutil.which(viewer):
            return viewer
    if dry_run:
        return "wlvncc"
    raise SpaceDependencyError(
        "No VNC viewer found in PATH (install wlvncc or tigervnc/vncviewer)."
    )


def attach_space(
    name: str,
    fullscreen: bool = False,
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    viewer = detect_vnc_viewer(dry_run=dry_run)
    if viewer == "wlvncc":
        command = ["wlvncc"]
        if fullscreen:
            command.append("--fullscreen")
        command.append(str(space["vnc_socket"]))
    else:
        command = ["vncviewer"]
        if fullscreen:
            command.append("-FullScreen")
        command.append(f"127.0.0.1::{space['vnc_port']}")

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
