from __future__ import annotations

import sys
from typing import Any

try:
    import curses
except ImportError:
    curses = None

from installer.hardware import HardwareProfile
from installer.tui_curses import run_curses_wizard
from installer.tui_plain import (
    DEFAULT_KEYMAPS,
    DEFAULT_TIMEZONES,
    InputFn,
    InstallRunnerFn,
    OutputFn,
    is_app_available,
    run_plain_wizard,
)


def run_tui_wizard(
    catalog: list[dict[str, Any]],
    hardware: HardwareProfile | None = None,
    dry_run: bool = False,
    input_fn: InputFn = input,
    output_fn: OutputFn = print,
    install_runner: InstallRunnerFn | None = None,
) -> dict[str, Any] | None:
    use_curses = (
        curses is not None
        and input_fn is input
        and output_fn is print
        and sys.stdin.isatty()
        and sys.stdout.isatty()
    )
    if use_curses:
        try:
            return run_curses_wizard(
                catalog=catalog,
                hardware=hardware,
                dry_run=dry_run,
                install_runner=install_runner,
            )
        except Exception:
            pass
    return run_plain_wizard(
        catalog=catalog,
        hardware=hardware,
        dry_run=dry_run,
        input_fn=input_fn,
        output_fn=output_fn,
    )
