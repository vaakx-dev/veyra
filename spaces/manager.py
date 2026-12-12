from __future__ import annotations

import json
import shutil
import subprocess
import time
from contextlib import ExitStack
from pathlib import Path
from typing import Any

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


def detect_compositor(prefer: str | None = None, *, dry_run: bool = False) -> str:
    if prefer and prefer != "sway":
        raise SpaceValidationError(f"Unsupported compositor '{prefer}' (expected sway).")
    if not dry_run and not shutil.which("sway"):
        raise SpaceDependencyError("Sway is required. Run veyra apps install agent-spaces.")
    return "sway"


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
    command = [
        "wayvnc",
        "--config=/dev/null",
        "--disable-resizing",
        "--socket=" + str(Path(space["runtime_dir"]) / "control.sock"),
        "--unix-socket",
        vnc_socket,
    ]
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
    (rt_dir / "sway.conf").write_text(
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


def prepare_runtime(space: dict) -> Path:
    rt_dir = Path(space["runtime_dir"])
    if rt_dir != space_runtime_dir(space["name"]) or rt_dir.is_symlink():
        raise SpaceError("Unexpected space runtime directory. Recreate this space.")
    rt_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    rt_dir.chmod(0o700)
    (rt_dir / "sway.conf").write_text(
        "xwayland disable\n"
        "swaybg_command -\n"
        "default_border none\n"
        f"output * mode {int(space['width'])}x{int(space['height'])}\n"
    )
    for pattern in ("wayland-*", "sway-ipc.*.sock", "control.sock", "wayvnc.sock"):
        for stale in rt_dir.glob(pattern):
            if stale.is_socket():
                stale.unlink()
    Path(space["clipboard_file"]).touch(exist_ok=True)
    return rt_dir


def launch(command: list[str], env: dict[str, str], log_path: Path) -> subprocess.Popen:
    with log_path.open("ab") as log:
        return subprocess.Popen(
            command,
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=log,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )


def stop_child(child: subprocess.Popen) -> None:
    if child.poll() is not None:
        return
    child.terminate()
    try:
        child.wait(timeout=2)
    except subprocess.TimeoutExpired:
        child.kill()
        child.wait()


def connect_sway(space: dict, process: subprocess.Popen, directory: Path) -> None:
    display = wait_socket(process, directory, "wayland-*", "Sway")
    ipc = wait_socket(process, directory, f"sway-ipc.*.{process.pid}.sock", "Sway IPC")
    try:
        outputs = json.loads(
            subprocess.check_output(["swaymsg", "-s", str(ipc), "-r", "-t", "get_outputs"], timeout=4)
        )
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        raise SpaceError("Could not read the private Sway output") from exc
    expected = space["width"], space["height"]
    if not any(o["active"] and (o["rect"]["width"], o["rect"]["height"]) == expected for o in outputs):
        raise SpaceError("The virtual output did not match the requested resolution.")
    space.update(wayland_display=str(display), sway_socket=str(ipc))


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
        return dict(result, already_running=True)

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
    return dict(result, already_running=False)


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
