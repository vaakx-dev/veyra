from __future__ import annotations

import shutil
from contextlib import ExitStack
from pathlib import Path
from typing import Any

from spaces.runtime import (
    build_compositor_plan,
    build_wayvnc_plan,
    connect_sway,
    detect_compositor,
    launch,
    prepare_runtime,
    stop_child,
    wait_socket,
)
from spaces.state import (
    DEFAULT_HEIGHT,
    DEFAULT_WIDTH,
    SpaceDependencyError,
    SpaceError,
    SpaceExistsError,
    SpaceValidationError,
    allocate_vnc_port,
    atomic_write_json,
    get_space,
    is_pid_alive,
    isolated_environment,
    list_spaces,
    space_runtime_dir,
    space_state_path,
    terminate_pid,
    utc_now,
    validate_dimensions,
    validate_space_name,
)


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
        "vnc_port": allocate_vnc_port(list_spaces()),
        "clipboard_file": str(rt_dir / "clipboard"),
        "runtime_dir": str(rt_dir),
        "created_at": now,
        "updated_at": now,
    }

    if dry_run:
        result: dict[str, Any] = {"space": space, "state_path": str(state_path), "dry_run": True}
        if start:
            result["start_plan"] = {
                "compositor": build_compositor_plan(space, dry_run=True),
                "wayvnc": build_wayvnc_plan(space, dry_run=True),
            }
        return result

    prepare_runtime(space)
    atomic_write_json(state_path, space)
    if start:
        return start_space(validated, dry_run=False)
    return {"space": space, "state_path": str(state_path), "dry_run": False}


def start_space(
    name: str,
    *,
    compositor: str | None = None,
    dry_run: bool = False,
) -> dict[str, Any]:
    space = get_space(name)
    compositor_plan = build_compositor_plan(space, compositor=compositor, dry_run=dry_run)
    wayvnc_plan = build_wayvnc_plan(space, dry_run=dry_run)
    result = {"space": space, "dry_run": dry_run, "compositor": compositor_plan, "wayvnc": wayvnc_plan}
    if dry_run:
        return result

    if space.get("status") == "running":
        if not is_pid_alive(space.get("vnc_pid")) or not Path(space["vnc_socket"]).is_socket():
            raise SpaceError("The viewer stopped. Stop and start the space to recover.")
        return {**result, "already_running": True}

    directory = prepare_runtime(space)
    env = isolated_environment()
    env.update(compositor_plan["env"])
    env.pop("WAYLAND_DISPLAY", None)

    with ExitStack() as rollback:
        sway = launch(compositor_plan["command"], env, directory / "compositor.log")
        rollback.callback(stop_child, sway)
        connect_sway(space, sway, directory)

        wayvnc_plan["env"]["WAYLAND_DISPLAY"] = space["wayland_display"]
        env.update(wayvnc_plan["env"])
        viewer = launch(wayvnc_plan["command"], env, directory / "wayvnc.log")
        rollback.callback(stop_child, viewer)
        wait_socket(viewer, directory, "wayvnc.sock", "WayVNC")
        wait_socket(viewer, directory, "control.sock", "WayVNC control")
        if sway.poll() is not None or viewer.poll() is not None:
            raise SpaceError("The compositor or WayVNC exited during startup.")

        space.update(
            status="running",
            pid=sway.pid,
            vnc_pid=viewer.pid,
            compositor=compositor_plan["compositor"],
            updated_at=utc_now(),
        )
        atomic_write_json(space_state_path(space["name"]), space)
        rollback.pop_all()
    return {**result, "already_running": False}


def stop_space(name: str, *, dry_run: bool = False) -> dict[str, Any]:
    space = get_space(name)
    pids = [pid for pid in (space.get("vnc_pid"), space.get("pid")) if isinstance(pid, int)]
    if dry_run:
        return {"space": space, "dry_run": True, "pids": pids}

    for pid in pids:
        terminate_pid(pid)
    Path(space["vnc_socket"]).unlink(missing_ok=True)
    space.update(status="stopped", pid=None, vnc_pid=None, updated_at=utc_now())
    atomic_write_json(space_state_path(space["name"]), space)
    return {"space": space, "dry_run": False, "pids": pids}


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
    state_path.unlink(missing_ok=True)
    if rt_dir.exists():
        shutil.rmtree(rt_dir, ignore_errors=True)
    return {"name": space["name"], "destroyed": True, "dry_run": False}
