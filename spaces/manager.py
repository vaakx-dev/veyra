from __future__ import annotations

import ctypes
import json
import os
import re
import shutil
import signal
import subprocess
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

SPACE_NAME_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,31}$")
COMPOSITOR_CANDIDATES: tuple[str, ...] = ("cage", "labwc", "weston")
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


def detect_compositor(prefer: str | None = None, *, dry_run: bool = False) -> str:
    if prefer:
        if prefer not in COMPOSITOR_CANDIDATES:
            allowed = ", ".join(COMPOSITOR_CANDIDATES)
            raise SpaceValidationError(f"Unsupported compositor '{prefer}' (expected one of: {allowed}).")
        if shutil.which(prefer) or dry_run:
            return prefer
        raise SpaceDependencyError(f"Compositor '{prefer}' not found in PATH.")
    for candidate in COMPOSITOR_CANDIDATES:
        if shutil.which(candidate):
            return candidate
    if dry_run:
        return COMPOSITOR_CANDIDATES[0]
    raise SpaceDependencyError(
        "No headless Wayland compositor found in PATH (install cage, labwc, or weston)."
    )


def build_compositor_plan(
    space: dict[str, Any],
    *,
    compositor: str | None = None,
    dry_run: bool = False,
) -> dict[str, Any]:
    selected = detect_compositor(prefer=compositor, dry_run=dry_run)
    wayland_display = str(space["wayland_display"])
    width = int(space["width"])
    height = int(space["height"])

    env = {
        "WLR_BACKENDS": "headless",
        "WLR_LIBINPUT_NO_DEVICES": "1",
        "WLR_HEADLESS_OUTPUTS": "1",
        "WAYLAND_DISPLAY": wayland_display,
        "VEYRA_SPACE": str(space["name"]),
        "VEYRA_SPACE_WIDTH": str(width),
        "VEYRA_SPACE_HEIGHT": str(height),
    }

    if selected == "cage":
        command = ["cage", "-s", "--", "sh", "-c", "sleep infinity"]
    elif selected == "labwc":
        command = ["labwc"]
    else:
        command = [
            "weston",
            "--backend=headless",
            f"--width={width}",
            f"--height={height}",
            f"--socket={wayland_display}",
        ]

    return {
        "compositor": selected,
        "command": command,
        "env": env,
    }


def build_wayvnc_plan(space: dict[str, Any], *, dry_run: bool = False) -> dict[str, Any]:
    if not shutil.which("wayvnc") and not dry_run:
        raise SpaceDependencyError("wayvnc not found in PATH (install wayvnc).")
    vnc_socket = str(space["vnc_socket"])
    command = ["wayvnc", "--unix-socket", vnc_socket]
    env = {
        "WAYLAND_DISPLAY": str(space["wayland_display"]),
        "VEYRA_SPACE": str(space["name"]),
    }
    return {
        "command": command,
        "env": env,
        "vnc_socket": vnc_socket,
        "vnc_port": int(space["vnc_port"]),
    }


def create_space(
    name: str,
    *,
    width: int = DEFAULT_WIDTH,
    height: int = DEFAULT_HEIGHT,
    start: bool = False,
    dry_run: bool = False,
) -> dict[str, Any]:
    validated = validate_space_name(name)
    w, h = validate_dimensions(width, height)
    state_path = space_state_path(validated)
    if state_path.exists():
        raise SpaceExistsError(f"Space '{validated}' already exists.")

    existing = list_spaces()
    rt_dir = space_runtime_dir(validated)
    now = utc_now()
    space: dict[str, Any] = {
        "name": validated,
        "wayland_display": f"veyra-space-{validated}",
        "width": w,
        "height": h,
        "status": "stopped",
        "pid": None,
        "vnc_pid": None,
        "compositor": None,
        "vnc_socket": str(rt_dir / "wayvnc.sock"),
        "vnc_port": allocate_vnc_port(existing),
        "clipboard_file": str(rt_dir / "clipboard"),
        "runtime_dir": str(rt_dir),
        "created_at": now,
        "updated_at": now,
    }

    if dry_run:
        result: dict[str, Any] = {
            "space": space,
            "state_path": str(state_path),
            "dry_run": True,
        }
        if start:
            result["start_plan"] = {
                "compositor": build_compositor_plan(space, dry_run=True),
                "wayvnc": build_wayvnc_plan(space, dry_run=True),
            }
        return result

    rt_dir.mkdir(parents=True, exist_ok=True)
    Path(space["clipboard_file"]).touch(exist_ok=True)
    atomic_write_json(state_path, space)

    if start:
        return start_space(validated, dry_run=False)

    return {
        "space": space,
        "state_path": str(state_path),
        "dry_run": False,
    }


def start_space(
    name: str,
    *,
    compositor: str | None = None,
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    compositor_plan = build_compositor_plan(space, compositor=compositor, dry_run=dry_run)
    wayvnc_plan = build_wayvnc_plan(space, dry_run=dry_run)

    if dry_run:
        return {
            "space": space,
            "dry_run": True,
            "compositor": compositor_plan,
            "wayvnc": wayvnc_plan,
        }

    if space.get("status") == "running" and is_pid_alive(space.get("pid")):
        return {
            "space": space,
            "dry_run": False,
            "already_running": True,
            "compositor": compositor_plan,
            "wayvnc": wayvnc_plan,
        }

    rt_dir = Path(space["runtime_dir"])
    rt_dir.mkdir(parents=True, exist_ok=True)
    Path(space["clipboard_file"]).touch(exist_ok=True)
    vnc_sock_path = Path(space["vnc_socket"])
    if vnc_sock_path.exists():
        vnc_sock_path.unlink(missing_ok=True)

    comp_env = dict(os.environ)
    comp_env.update(compositor_plan["env"])
    comp_log = (rt_dir / "compositor.log").open("ab")
    try:
        comp_proc = subprocess.Popen(
            compositor_plan["command"],
            env=comp_env,
            stdin=subprocess.DEVNULL,
            stdout=comp_log,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
    finally:
        comp_log.close()

    time.sleep(0.2)

    vnc_env = dict(os.environ)
    vnc_env.update(wayvnc_plan["env"])
    vnc_log = (rt_dir / "wayvnc.log").open("ab")
    try:
        vnc_proc = subprocess.Popen(
            wayvnc_plan["command"],
            env=vnc_env,
            stdin=subprocess.DEVNULL,
            stdout=vnc_log,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
    except Exception:
        terminate_pid(comp_proc.pid)
        raise
    finally:
        vnc_log.close()

    space["status"] = "running"
    space["pid"] = comp_proc.pid
    space["vnc_pid"] = vnc_proc.pid
    space["compositor"] = compositor_plan["compositor"]
    space["updated_at"] = utc_now()
    atomic_write_json(space_state_path(space["name"]), space)

    return {
        "space": space,
        "dry_run": False,
        "already_running": False,
        "compositor": compositor_plan,
        "wayvnc": wayvnc_plan,
    }


def stop_space(name: str, *, dry_run: bool = False) -> dict[str, Any]:
    space = get_space(name)
    pids = [pid for pid in (space.get("vnc_pid"), space.get("pid")) if isinstance(pid, int)]

    if dry_run:
        return {
            "space": space,
            "dry_run": True,
            "pids": pids,
        }

    for pid in pids:
        terminate_pid(pid)

    vnc_sock_path = Path(space["vnc_socket"])
    if vnc_sock_path.exists():
        vnc_sock_path.unlink(missing_ok=True)

    space["status"] = "stopped"
    space["pid"] = None
    space["vnc_pid"] = None
    space["updated_at"] = utc_now()
    atomic_write_json(space_state_path(space["name"]), space)

    return {
        "space": space,
        "dry_run": False,
        "pids": pids,
    }


def destroy_space(
    name: str,
    *,
    force: bool = False,
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    if space.get("status") == "running" and not force:
        raise SpaceError(f"Space '{space['name']}' is running. Stop it first or pass --force.")

    state_path = space_state_path(space["name"])
    rt_dir = Path(space["runtime_dir"])

    if dry_run:
        return {
            "space": space,
            "dry_run": True,
            "force": force,
            "state_path": str(state_path),
            "runtime_dir": str(rt_dir),
        }

    if space.get("status") == "running":
        stop_space(space["name"], dry_run=False)

    if state_path.exists():
        state_path.unlink(missing_ok=True)
    if rt_dir.exists():
        shutil.rmtree(rt_dir, ignore_errors=True)

    return {
        "name": space["name"],
        "destroyed": True,
        "dry_run": False,
    }
