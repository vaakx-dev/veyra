from __future__ import annotations

import json
import os
import shutil
import subprocess
import time
from pathlib import Path
from typing import Any

from spaces.state import (
    DEFAULT_HEIGHT,
    DEFAULT_WIDTH,
    MAX_DIMENSION,
    MIN_DIMENSION,
    SPACE_NAME_RE,
    VNC_PORT_BASE,
    VNC_PORT_MAX,
    SpaceDependencyError,
    SpaceError,
    SpaceExistsError,
    SpaceNotFoundError,
    SpaceValidationError,
    allocate_vnc_port,
    atomic_write_json,
    get_space,
    is_pid_alive,
    list_spaces,
    load_json_file,
    reconcile_space,
    runtime_root,
    space_runtime_dir,
    space_state_path,
    spaces_dir,
    terminate_pid,
    utc_now,
    validate_dimensions,
    validate_space_name,
)

COMPOSITOR_CANDIDATES: tuple[str, ...] = ("sway",)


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
        "No headless Wayland compositor found in PATH (run veyra apps install agent-spaces)."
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

    env["XDG_RUNTIME_DIR"] = str(space["runtime_dir"])
    env["WLR_RENDERER"] = "pixman"
    command = ["sway", "-c", str(Path(space["runtime_dir"]) / "sway.conf")]

    return {
        "compositor": selected,
        "command": command,
        "env": env,
    }


def build_wayvnc_plan(space: dict[str, Any], *, dry_run: bool = False) -> dict[str, Any]:
    if not shutil.which("wayvnc") and not dry_run:
        raise SpaceDependencyError("wayvnc not found in PATH (install wayvnc).")
    vnc_socket = str(space["vnc_socket"])
    command = ["wayvnc", "--config=/dev/null", "--disable-resizing",
               "--socket=" + str(Path(space["runtime_dir"]) / "control.sock"),
               "--unix-socket", vnc_socket]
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

    rt_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    if rt_dir != space_runtime_dir(space["name"]) or rt_dir.is_symlink():
        raise SpaceError("Unexpected space runtime directory. Recreate this space.")
    rt_dir.chmod(0o700)
    (rt_dir/"sway.conf").write_text(
        "xwayland disable\n"
        "swaybg_command -\n"
        "default_border none\n"
        f"output * mode {int(space['width'])}x{int(space['height'])}\n"
    )
    for pattern in ("wayland-*", "sway-ipc.*.sock", "control.sock"):
        for stale in rt_dir.glob(pattern):
            if stale.is_socket():
                stale.unlink()
    Path(space["clipboard_file"]).touch(exist_ok=True)
    atomic_write_json(state_path, space)

    if start:
        return start_space(validated, dry_run=False)

    return {
        "space": space,
        "state_path": str(state_path),
        "dry_run": False,
    }


def wait_socket(process, directory, pattern, label):
    deadline = time.monotonic() + 6
    while process.poll() is None and time.monotonic() < deadline:
        for path in directory.glob(pattern):
            if path.is_socket():
                return path
        time.sleep(0.04)
    raise SpaceError(f"{label} did not start. See logs in {directory}")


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

    if space.get("status") == "running" and not (
        is_pid_alive(space.get("vnc_pid")) and Path(space["vnc_socket"]).is_socket()
    ):
        raise SpaceError("The viewer stopped. Stop and start the space to recover.")
    if space.get("status") == "running" and is_pid_alive(space.get("pid")):
        return {
            "space": space,
            "dry_run": False,
            "already_running": True,
            "compositor": compositor_plan,
            "wayvnc": wayvnc_plan,
        }

    rt_dir = Path(space["runtime_dir"])
    rt_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    if rt_dir != space_runtime_dir(space["name"]) or rt_dir.is_symlink():
        raise SpaceError("Unexpected space runtime directory. Recreate this space.")
    rt_dir.chmod(0o700)
    (rt_dir/"sway.conf").write_text(
        "xwayland disable\n"
        "swaybg_command -\n"
        "default_border none\n"
        f"output * mode {int(space['width'])}x{int(space['height'])}\n"
    )
    for pattern in ("wayland-*", "sway-ipc.*.sock", "control.sock"):
        for stale in rt_dir.glob(pattern):
            if stale.is_socket():
                stale.unlink()
    Path(space["clipboard_file"]).touch(exist_ok=True)
    vnc_sock_path = Path(space["vnc_socket"])
    if vnc_sock_path.exists():
        vnc_sock_path.unlink(missing_ok=True)

    comp_env = dict(os.environ)
    comp_env.update(compositor_plan["env"])
    for key in ("WAYLAND_DISPLAY","WAYLAND_SOCKET","DISPLAY","NIRI_SOCKET","SWAYSOCK","I3SOCK","DBUS_SESSION_BUS_ADDRESS"):
        comp_env.pop(key,None)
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

    vnc_proc = None
    try:
        display = wait_socket(comp_proc,rt_dir,"wayland-*","Sway")
        ipc = wait_socket(comp_proc,rt_dir,f"sway-ipc.*.{comp_proc.pid}.sock","Sway IPC")
        try:
            outputs = json.loads(subprocess.check_output(
                ["swaymsg","-s",str(ipc),"-r","-t","get_outputs"],timeout=4))
        except (OSError,ValueError,subprocess.SubprocessError) as exc:
            raise SpaceError("Could not read the private Sway output") from exc
        if not any(o["active"] and o["rect"]["width"] == space["width"]
                   and o["rect"]["height"] == space["height"] for o in outputs):
            raise SpaceError("The virtual output did not match the requested resolution.")
        space["wayland_display"] = str(display)
        space["sway_socket"] = str(ipc)
        wayvnc_plan = build_wayvnc_plan(space)
        vnc_env = dict(comp_env, **wayvnc_plan["env"])
        with (rt_dir / "wayvnc.log").open("ab") as log:
            vnc_proc = subprocess.Popen(wayvnc_plan["command"],env=vnc_env,
                stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT,start_new_session=True)
        wait_socket(vnc_proc,rt_dir,"wayvnc.sock","WayVNC")
        wait_socket(vnc_proc,rt_dir,"control.sock","WayVNC control")
        if comp_proc.poll() is not None or vnc_proc.poll() is not None:
            raise SpaceError("The compositor or WayVNC exited during startup.")
    except BaseException:
        for child in (vnc_proc,comp_proc):
            if child and child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()
        raise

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
