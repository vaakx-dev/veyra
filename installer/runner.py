from __future__ import annotations

import collections
import os
import re
import signal
import subprocess
import threading
from typing import Any, Callable

ProgressCallback = Callable[[dict[str, Any]], None]

INSTALL_STEPS: tuple[str, ...] = (
    "Partitioning & formatting disk",
    "Installing base system",
    "Generating filesystem table (fstab)",
    "Writing system configuration",
    "Installing Limine bootloader",
    "Configuring system & user",
    "Installing opt-in applications",
    "Finalizing installation",
)


def _emit(callback: ProgressCallback | None, event: dict[str, Any]) -> None:
    if callback is not None:
        callback(event)


def _emit_step(callback: ProgressCallback | None, index: int, status: str) -> None:
    _emit(
        callback,
        {
            "type": "step",
            "index": index,
            "total": len(INSTALL_STEPS),
            "label": INSTALL_STEPS[index - 1],
            "status": status,
        },
    )


def _pick_error_line(lines: list[str]) -> str:
    error_pattern = re.compile(r"(?:error:|failed)", re.IGNORECASE)
    for line in reversed(lines):
        if error_pattern.search(line):
            return line
    if lines:
        return lines[-1]
    return "command exited with non-zero status"


def _format_command_error(cmd: list[str], rc: int, tail_lines: list[str]) -> str:
    prog = cmd[0] if cmd else "command"
    detail = _pick_error_line(tail_lines)
    msg = f"{prog} failed (exit {rc}): {detail}"
    if len(msg) > 200:
        return msg[:197] + "..."
    return msg


def _terminate_process_group(proc: subprocess.Popen[str]) -> None:
    if os.name != "nt":
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except OSError:
            pass
        try:
            proc.wait(timeout=3)
            return
        except subprocess.TimeoutExpired:
            pass
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            pass
    try:
        proc.kill()
    except OSError:
        pass


def _run_logged(
    cmd: list[str],
    progress_cb: ProgressCallback | None = None,
    timeout: float | None = None,
    env: dict[str, str] | None = None,
) -> None:
    tail: collections.deque[str] = collections.deque(maxlen=25)
    run_env = os.environ.copy() if env is None else dict(env)
    run_env.setdefault("PYTHONUNBUFFERED", "1")
    popen_kwargs: dict[str, Any] = {
        "stdin": subprocess.DEVNULL,
        "stdout": subprocess.PIPE,
        "stderr": subprocess.STDOUT,
        "text": True,
        "errors": "replace",
        "env": run_env,
    }
    if os.name != "nt":
        popen_kwargs["start_new_session"] = True
    proc = subprocess.Popen(cmd, **popen_kwargs)
    timed_out = threading.Event()
    timer: threading.Timer | None = None
    if timeout is not None and timeout > 0:
        def _on_timeout() -> None:
            timed_out.set()
            _terminate_process_group(proc)

        timer = threading.Timer(timeout, _on_timeout)
        timer.daemon = True
        timer.start()
    try:
        if proc.stdout is not None:
            for raw_line in proc.stdout:
                line = raw_line.strip()
                if not line:
                    continue
                tail.append(line)
                _emit(progress_cb, {"type": "log", "line": line})
            proc.stdout.close()
        rc = proc.wait()
    finally:
        if timer is not None:
            timer.cancel()
    if timed_out.is_set():
        prog = cmd[0] if cmd else "command"
        raise RuntimeError(f"{prog} timed out after {int(timeout)}s")
    if rc != 0:
        raise RuntimeError(_format_command_error(cmd, rc, list(tail)))
