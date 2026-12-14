#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

REPO_ROOT_DEFAULT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT_DEFAULT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT_DEFAULT))

from installer.chroot import persist_live_nm_connections
from installer.executor import execute_install_plan as _execute_install_plan
from installer.network import connect_wifi, scan_wifi
from installer.offline import _find_live_squashfs
from installer.pacman import _ensure_mirrorlist, _ensure_pacman_keyring
from installer.plan import (
    _run_preflight_checks,
    _serializable_plan,
    build_install_plan,
    format_install_plan,
)
from installer.probe import build_probe_payload, load_app_catalog
from installer.runner import ProgressCallback
from installer.tui import run_tui_wizard


def execute_install_plan(
    plan: dict[str, Any],
    dry_run: bool = False,
    progress_cb: ProgressCallback | None = None,
) -> None:
    _execute_install_plan(
        plan,
        dry_run=dry_run,
        progress_cb=progress_cb,
        run_preflight=_run_preflight_checks,
        find_live_squashfs=_find_live_squashfs,
        ensure_mirrorlist=_ensure_mirrorlist,
        ensure_pacman_keyring=_ensure_pacman_keyring,
        persist_nm_connections=persist_live_nm_connections,
    )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="veyra-install", description="Veyra Linux installer")
    parser.add_argument("--config", type=Path, default=None, help="Path to JSON install plan")
    parser.add_argument("--apply-config", type=Path, default=None, help="Apply install config JSON")
    parser.add_argument("--dry-run", action="store_true", help="Print install plan without modifying disks")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit install plan as JSON")
    parser.add_argument("--json-progress", action="store_true", help="Emit newline-delimited JSON progress events")
    parser.add_argument("--probe-json", action="store_true", help="Probe hardware, disks, network, and apps as JSON")
    parser.add_argument("--wifi-scan", action="store_true", help="Scan Wi-Fi networks as JSON")
    parser.add_argument("--wifi-connect", type=str, default=None, help="Connect to a Wi-Fi SSID and output JSON")
    parser.add_argument("--wifi-password", type=str, default="", help="Password for --wifi-connect")
    parser.add_argument("--wifi-password-stdin", action="store_true", help="Read Wi-Fi password from stdin")
    parser.add_argument("--tui", action="store_true", help="Launch interactive TUI installer")
    parser.add_argument("--repo-root", type=Path, default=REPO_ROOT_DEFAULT, help="Path to Veyra repository root")
    return parser.parse_args(argv)


def _json_progress_emitter(event: dict[str, Any]) -> None:
    print(json.dumps(event), flush=True)


def _print_dry_run_plan(plan: dict[str, Any], as_json: bool) -> None:
    if as_json:
        print(json.dumps(_serializable_plan(plan), indent=2))
    else:
        print(format_install_plan(plan), end="")


def _run_config_mode(args: argparse.Namespace, config_path: Path, repo_root: Path) -> int:
    try:
        config = json.loads(config_path.read_text(encoding="utf-8"))
        plan = build_install_plan(config=config, repo_root=repo_root, dry_run=args.dry_run)
    except Exception as exc:
        if args.json_progress:
            _json_progress_emitter({"type": "error", "message": str(exc)})
            return 1
        raise

    if args.json_progress:
        try:
            execute_install_plan(plan, dry_run=args.dry_run, progress_cb=_json_progress_emitter)
            return 0
        except Exception as exc:
            _json_progress_emitter({"type": "error", "message": str(exc)})
            return 1

    if args.dry_run:
        _print_dry_run_plan(plan, args.as_json)
        return 0

    execute_install_plan(plan, dry_run=False)
    print("Veyra Linux installation complete. Reboot to enter Limine.")
    return 0


def _run_interactive_mode(args: argparse.Namespace, repo_root: Path) -> int:
    catalog = load_app_catalog(repo_root)
    if args.dry_run:
        config = run_tui_wizard(catalog=catalog, dry_run=True)
        if config is None:
            return 0
        plan = build_install_plan(config=config, repo_root=repo_root, dry_run=True)
        _print_dry_run_plan(plan, args.as_json)
        return 0

    executed_in_tui = False

    def _tui_runner(cfg: dict[str, Any], on_event: ProgressCallback) -> None:
        nonlocal executed_in_tui
        plan_obj = build_install_plan(config=cfg, repo_root=repo_root, dry_run=False)
        execute_install_plan(plan_obj, dry_run=False, progress_cb=on_event)
        executed_in_tui = True

    config = run_tui_wizard(catalog=catalog, dry_run=False, install_runner=_tui_runner)
    if config is None:
        return 0

    if not executed_in_tui:
        plan = build_install_plan(config=config, repo_root=repo_root, dry_run=False)
        execute_install_plan(plan, dry_run=False)
        print("Veyra Linux installation complete. Reboot to enter Limine.")
    return 0


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    repo_root = args.repo_root.resolve()

    if args.probe_json:
        print(json.dumps(build_probe_payload(repo_root=repo_root)))
        return 0

    if args.wifi_scan:
        print(json.dumps(scan_wifi()))
        return 0

    if args.wifi_connect is not None:
        password = sys.stdin.readline().rstrip("\r\n") if args.wifi_password_stdin else args.wifi_password
        result = connect_wifi(args.wifi_connect, password)
        print(json.dumps(result))
        return 0 if result.get("ok") else 1

    config_path = args.apply_config or args.config
    if config_path is not None:
        return _run_config_mode(args, config_path, repo_root)

    return _run_interactive_mode(args, repo_root)


if __name__ == "__main__":
    raise SystemExit(main())
