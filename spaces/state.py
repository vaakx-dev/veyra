from __future__ import annotations

import ctypes
import json
import os
import re
import signal
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

SPACE_NAME_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,31}$")
DEFAULT_WIDTH = 1920
DEFAULT_HEIGHT = 1080
MIN_DIMENSION = 320
MAX_DIMENSION = 7680
VNC_PORT_BASE = 5910
VNC_PORT_MAX = 5999


class SpaceError(Exception):
    pass


class SpaceValidationError(SpaceError):
    pass


class SpaceExistsError(SpaceError):
    pass


class SpaceNotFoundError(SpaceError):
    pass


class SpaceDependencyError(SpaceError):
    pass


ISOLATION_STRIP_KEYS: tuple[str, ...] = (
    "DISPLAY",
    "WAYLAND_DISPLAY",
    "WAYLAND_SOCKET",
    "DBUS_SESSION_BUS_ADDRESS",
    "NIRI_SOCKET",
    "HYPRLAND_INSTANCE_SIGNATURE",
    "SWAYSOCK",
    "I3SOCK",
)


def isolated_environment(base: dict[str, str] | None = None) -> dict[str, str]:
    source = os.environ if base is None else base
    return {key: value for key, value in source.items() if key not in ISOLATION_STRIP_KEYS}


def utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def validate_space_name(name: str) -> str:
    if not isinstance(name, str) or not SPACE_NAME_RE.match(name):
        raise SpaceValidationError(
            f"Invalid space name '{name}': must match ^[a-z0-9][a-z0-9_-]{{0,31}}$."
        )
    return name


def validate_dimensions(width: int, height: int) -> tuple[int, int]:
    if not isinstance(width, int) or not isinstance(height, int):
        raise SpaceValidationError("Resolution width and height must be integers.")
    if width < MIN_DIMENSION or width > MAX_DIMENSION:
        raise SpaceValidationError(f"Width must be between {MIN_DIMENSION} and {MAX_DIMENSION}.")
    if height < MIN_DIMENSION or height > MAX_DIMENSION:
        raise SpaceValidationError(f"Height must be between {MIN_DIMENSION} and {MAX_DIMENSION}.")
    return width, height


def spaces_dir() -> Path:
    override = os.environ.get("VEYRA_SPACES_DIR")
    if override:
        return Path(override)
    cfg_dir = os.environ.get("VEYRA_CONFIG_DIR")
    if cfg_dir:
        return Path(cfg_dir) / "spaces"
    xdg_config = os.environ.get("XDG_CONFIG_HOME")
    if xdg_config:
        return Path(xdg_config) / "veyra" / "spaces"
    home = os.environ.get("HOME")
    if home:
        return Path(home) / ".config" / "veyra" / "spaces"
    return Path.home() / ".config" / "veyra" / "spaces"


def runtime_root() -> Path:
    xdg_runtime = os.environ.get("XDG_RUNTIME_DIR")
    if xdg_runtime:
        return Path(xdg_runtime) / "veyra-spaces"
    return spaces_dir() / ".runtime"


def space_runtime_dir(name: str) -> Path:
    return runtime_root() / validate_space_name(name)


def space_state_path(name: str) -> Path:
    return spaces_dir() / f"{validate_space_name(name)}.json"


def atomic_write_json(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(json.dumps(data, indent=2) + "\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp_path, path)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)
        raise


def load_json_file(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        raise SpaceError(f"Corrupt space state file: {path}")
    return data


def is_pid_alive(pid: int | None) -> bool:
    if pid is None or not isinstance(pid, int) or pid <= 0:
        return False
    if os.name == "nt":
        kernel32 = ctypes.windll.kernel32
        handle = kernel32.OpenProcess(0x1000, False, pid)
        if not handle:
            return False
        try:
            exit_code = ctypes.c_ulong()
            if not kernel32.GetExitCodeProcess(handle, ctypes.byref(exit_code)):
                return False
            return exit_code.value == 259
        finally:
            kernel32.CloseHandle(handle)
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return False


def terminate_pid(pid: int | None, timeout: float = 2.0) -> None:
    if not is_pid_alive(pid) or pid is None:
        return
    if os.name == "nt":
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            return
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if not is_pid_alive(pid):
                return
            time.sleep(0.05)
        return
    try:
        os.kill(pid, signal.SIGTERM)
    except OSError:
        return
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if not is_pid_alive(pid):
            return
        time.sleep(0.05)
    try:
        os.kill(pid, signal.SIGKILL)
    except OSError:
        pass


def reconcile_space(space: dict[str, Any]) -> dict[str, Any]:
    updated = dict(space)
    if updated.get("status") == "running" and not is_pid_alive(updated.get("pid")):
        updated["status"] = "stopped"
        updated["pid"] = None
        updated["vnc_pid"] = None
        updated["updated_at"] = utc_now()
        name = updated.get("name")
        if isinstance(name, str) and SPACE_NAME_RE.match(name):
            state_file = space_state_path(name)
            if state_file.is_file():
                atomic_write_json(state_file, updated)
    return updated


def allocate_vnc_port(existing: list[dict[str, Any]]) -> int:
    used = {
        item.get("vnc_port")
        for item in existing
        if isinstance(item.get("vnc_port"), int)
    }
    for port in range(VNC_PORT_BASE, VNC_PORT_MAX + 1):
        if port not in used:
            return port
    return VNC_PORT_BASE


def list_spaces() -> list[dict[str, Any]]:
    root = spaces_dir()
    if not root.is_dir():
        return []
    items: list[dict[str, Any]] = []
    for entry in sorted(root.glob("*.json")):
        if entry.name.startswith("."):
            continue
        try:
            data = load_json_file(entry)
        except (OSError, json.JSONDecodeError, SpaceError):
            continue
        if "name" not in data:
            continue
        items.append(reconcile_space(data))
    items.sort(key=lambda item: str(item.get("name", "")))
    return items


def get_space(name: str) -> dict[str, Any]:
    validated = validate_space_name(name)
    path = space_state_path(validated)
    if not path.is_file():
        raise SpaceNotFoundError(f"Space '{validated}' does not exist.")
    return reconcile_space(load_json_file(path))
