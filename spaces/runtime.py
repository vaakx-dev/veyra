from __future__ import annotations

import json
import shutil
import subprocess
import time
from pathlib import Path
from typing import Any

from spaces.state import (
    SpaceDependencyError,
    SpaceError,
    SpaceValidationError,
    space_runtime_dir,
)

STALE_SOCKETS = ("wayland-*", "sway-ipc.*.sock", "control.sock", "wayvnc.sock")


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
    env = {
        "WLR_BACKENDS": "headless",
        "WLR_LIBINPUT_NO_DEVICES": "1",
        "WLR_HEADLESS_OUTPUTS": "1",
        "WAYLAND_DISPLAY": str(space["wayland_display"]),
        "VEYRA_SPACE": str(space["name"]),
        "VEYRA_SPACE_WIDTH": str(int(space["width"])),
        "VEYRA_SPACE_HEIGHT": str(int(space["height"])),
        "XDG_RUNTIME_DIR": str(space["runtime_dir"]),
        "WLR_RENDERER": "pixman",
    }
    return {
        "compositor": selected,
        "command": ["sway", "-c", str(Path(space["runtime_dir"]) / "sway.conf")],
        "env": env,
    }


def build_wayvnc_plan(space: dict[str, Any], *, dry_run: bool = False) -> dict[str, Any]:
    if not dry_run and not shutil.which("wayvnc"):
        raise SpaceDependencyError("wayvnc not found in PATH (install wayvnc).")
    vnc_socket = str(space["vnc_socket"])
    return {
        "command": [
            "wayvnc",
            "--config=/dev/null",
            "--disable-resizing",
            f"--socket={Path(space['runtime_dir']) / 'control.sock'}",
            "--unix-socket",
            vnc_socket,
        ],
        "env": {
            "WAYLAND_DISPLAY": str(space["wayland_display"]),
            "VEYRA_SPACE": str(space["name"]),
        },
        "vnc_socket": vnc_socket,
        "vnc_port": int(space["vnc_port"]),
    }


def prepare_runtime(space: dict[str, Any]) -> Path:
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
    for pattern in STALE_SOCKETS:
        for stale in rt_dir.glob(pattern):
            if stale.is_socket():
                stale.unlink()
    Path(space["clipboard_file"]).touch(exist_ok=True)
    return rt_dir


def wait_socket(process: subprocess.Popen[Any], directory: Path, pattern: str, label: str) -> Path:
    deadline = time.monotonic() + 6
    while process.poll() is None and time.monotonic() < deadline:
        for path in directory.glob(pattern):
            if path.is_socket():
                return path
        time.sleep(0.04)
    raise SpaceError(f"{label} did not start. See logs in {directory}")


def launch(command: list[str], env: dict[str, str], log_path: Path) -> subprocess.Popen[Any]:
    with log_path.open("ab") as log:
        return subprocess.Popen(
            command,
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=log,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )


def stop_child(child: subprocess.Popen[Any]) -> None:
    if child.poll() is not None:
        return
    child.terminate()
    try:
        child.wait(timeout=2)
    except subprocess.TimeoutExpired:
        child.kill()
        child.wait()


def connect_sway(space: dict[str, Any], process: subprocess.Popen[Any], directory: Path) -> None:
    display = wait_socket(process, directory, "wayland-*", "Sway")
    ipc = wait_socket(process, directory, f"sway-ipc.*.{process.pid}.sock", "Sway IPC")
    try:
        outputs = json.loads(
            subprocess.check_output(["swaymsg", "-s", str(ipc), "-r", "-t", "get_outputs"], timeout=4)
        )
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        raise SpaceError("Could not read the private Sway output") from exc
    expected = (space["width"], space["height"])
    if not any(o["active"] and (o["rect"]["width"], o["rect"]["height"]) == expected for o in outputs):
        raise SpaceError("The virtual output did not match the requested resolution.")
    space.update(wayland_display=str(display), sway_socket=str(ipc))
