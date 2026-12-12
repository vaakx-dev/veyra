#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

REPO_ROOT_DEFAULT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT_DEFAULT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT_DEFAULT))

from installer.bootloader import build_bootloader_config
from installer.chroot import (
    OPT_IN_APP_TIMEOUT_SECONDS,
    _cleanup_mount,
    _install_opt_in_apps_in_chroot,
    add_mkinitcpio_modules,
    configure_mkinitcpio_fast_compression,
    enable_locale_in_gen,
    persist_live_nm_connections,
    render_greetd_config,
    render_greetd_pam_config,
    render_greetd_service_dropin,
    render_greeter_niri_config,
    set_chroot_passwords,
    strip_fstab_subvolid,
)
from installer.disk import DiskPlan, execute_disk_plan
from installer.hardware import NVIDIA_KMS_MODULES, HardwareProfile
from installer.network import connect_wifi, scan_wifi
from installer.offline import (
    DEFAULT_LINUX_PRESET,
    LIVE_BOOTMNT_ROOT,
    LIVE_SQUASHFS_REL,
    _cleanup_live_iso_files,
    _copy_host_pacman_keyring,
    _ensure_target_kernel_and_ucode,
    _find_live_squashfs,
    _install_base_system_offline,
)
from installer.pacman import (
    DEFAULT_MIRRORS,
    DEFAULT_PARALLEL_DOWNLOADS,
    LOCAL_REPO_DB_NAME,
    LOCAL_REPO_DIR,
    _configure_target_pacman_conf,
    _ensure_mirrorlist,
    _ensure_pacman_keyring as _ensure_pacman_keyring_impl,
    _missing_pacman_packages,
    _run_pacman_with_retry,
    build_pacstrap_pacman_conf,
    enable_multilib_in_pacman_conf,
    run_pacstrap,
    set_pacman_parallel_downloads,
)
from installer.plan import (
    ENABLED_SERVICES,
    PLACEHOLDER_UUID,
    _apply_bootloader_to_plan,
    _detect_root_uuid,
    _run_preflight_checks,
    _serializable_plan,
    build_install_plan,
    format_install_plan,
)
from installer.probe import (
    FALLBACK_TIMEZONES,
    build_probe_payload,
    filter_opt_in_apps,
    list_timezones,
    load_app_catalog,
    load_base_packages,
)
from installer.runner import (
    INSTALL_STEPS,
    ProgressCallback,
    _emit,
    _emit_step,
    _run_logged,
)
from installer.tui import run_tui_wizard


def _ensure_pacman_keyring(
    progress_cb: ProgressCallback | None = None,
    pubring_path: Path | None = None,
) -> bool:
    return _ensure_pacman_keyring_impl(
        progress_cb=progress_cb,
        pubring_path=pubring_path,
        run_fn=_run_logged,
    )


def execute_install_plan(
    plan: dict[str, Any],
    dry_run: bool = False,
    progress_cb: ProgressCallback | None = None,
) -> None:
    disk_plan: DiskPlan = plan["disk_plan_obj"]
    mount_root = plan["mount_root"]

    if dry_run:
        for idx in range(1, len(INSTALL_STEPS) + 1):
            _emit_step(progress_cb, idx, "running")
            _emit(progress_cb, {"type": "log", "line": f"[dry-run] {INSTALL_STEPS[idx - 1]}"})
            _emit_step(progress_cb, idx, "done")
        _emit(progress_cb, {"type": "done", "message": "Installation complete"})
        return

    _run_preflight_checks(plan)
    mounted = False

    try:
        _emit_step(progress_cb, 1, "running")
        execute_disk_plan(disk_plan, dry_run=False)
        mounted = True

        hw: HardwareProfile = plan["_hardware_obj"]
        real_uuid = _detect_root_uuid(
            disk_plan.root_partition,
            dry_run=False,
            override=plan.get("_root_uuid_override"),
        )
        _emit(progress_cb, {"type": "log", "line": f"Detected root Btrfs UUID: {real_uuid}"})
        _emit_step(progress_cb, 1, "done")

        _emit_step(progress_cb, 2, "running")
        live_sfs = _find_live_squashfs()
        if live_sfs is not None:
            _install_base_system_offline(
                mount_root=mount_root,
                sfs_path=live_sfs,
                hw=hw,
                progress_cb=progress_cb,
            )
        else:
            _emit(
                progress_cb,
                {
                    "type": "log",
                    "line": "No live squashfs image found; falling back to online pacstrap",
                },
            )
            _ensure_mirrorlist(progress_cb=progress_cb)
            _ensure_pacman_keyring(progress_cb=progress_cb)
            local_repo_dir = Path(plan.get("_local_repo_dir") or str(LOCAL_REPO_DIR))
            run_pacstrap(
                mount_root=mount_root,
                packages=plan["pacstrap_packages"],
                local_repo_dir=local_repo_dir,
                progress_cb=progress_cb,
            )
        _emit_step(progress_cb, 2, "done")

        _emit_step(progress_cb, 3, "running")
        fstab_proc = subprocess.run(
            plan["genfstab_command"],
            capture_output=True,
            text=True,
            check=True,
        )
        fstab_path = Path(mount_root) / "etc" / "fstab"
        fstab_path.parent.mkdir(parents=True, exist_ok=True)
        cleaned_fstab = strip_fstab_subvolid(fstab_proc.stdout)
        with fstab_path.open("a", encoding="utf-8") as handle:
            handle.write(cleaned_fstab)
        _emit_step(progress_cb, 3, "done")

        _emit_step(progress_cb, 4, "running")
        esp_paths_override = plan.get("_esp_paths_override")
        boot_root = Path(f"{mount_root}/boot")
        if hw.microcode_image and not (boot_root / hw.microcode_image).is_file():
            _emit(
                progress_cb,
                {
                    "type": "log",
                    "line": f"Microcode image {hw.microcode_image} not found in {boot_root}; omitting from limine.conf",
                },
            )
        bootloader = build_bootloader_config(
            root_uuid=real_uuid,
            efi_partition=disk_plan.efi_partition,
            mount_root=mount_root,
            microcode_image=hw.microcode_image,
            kernel_params=hw.kernel_params,
            esp_root=boot_root if esp_paths_override is None else None,
            existing_esp_paths=esp_paths_override,
            is_uefi=hw.is_uefi,
            mode=disk_plan.mode,
            target_disk=disk_plan.target_disk,
            boot_root=boot_root,
        )
        _apply_bootloader_to_plan(plan, bootloader)

        for file_path, content in plan["files_to_write"].items():
            target = Path(file_path)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content, encoding="utf-8")

        locale_gen_path = Path(mount_root) / "etc" / "locale.gen"
        locale_gen_text = locale_gen_path.read_text(encoding="utf-8") if locale_gen_path.is_file() else ""
        locale_gen_path.parent.mkdir(parents=True, exist_ok=True)
        locale_gen_path.write_text(enable_locale_in_gen(locale_gen_text, plan["locale"]), encoding="utf-8")

        _configure_target_pacman_conf(mount_root)

        mkinitcpio_path = Path(mount_root) / "etc" / "mkinitcpio.conf"
        if mkinitcpio_path.is_file():
            mk_text = mkinitcpio_path.read_text(encoding="utf-8")
            mk_text = configure_mkinitcpio_fast_compression(mk_text)
            if "nvidia" in hw.gpu_vendors:
                mk_text = add_mkinitcpio_modules(mk_text, NVIDIA_KMS_MODULES)
            mkinitcpio_path.write_text(mk_text, encoding="utf-8")

        persist_live_nm_connections(mount_root, progress_cb=progress_cb)
        _emit_step(progress_cb, 4, "done")

        _emit_step(progress_cb, 5, "running")
        for cmd in plan["bootloader"]["install_commands"]:
            _run_logged(cmd, progress_cb=progress_cb)
        _emit_step(progress_cb, 5, "done")

        _emit_step(progress_cb, 6, "running")
        password = str(plan.get("_password") or "")
        for cmd in plan["chroot_commands"]:
            if len(cmd) >= 4 and cmd[2] == "hwclock":
                subprocess.run(cmd, stdin=subprocess.DEVNULL, check=False)
                continue
            _run_logged(cmd, progress_cb=progress_cb)
            if len(cmd) >= 3 and cmd[2] == "useradd" and password:
                set_chroot_passwords(mount_root, plan["username"], password)
        _emit_step(progress_cb, 6, "done")

        _emit_step(progress_cb, 7, "running")
        _install_opt_in_apps_in_chroot(
            mount_root=mount_root,
            username=plan["username"],
            selected_apps=plan["selected_apps"],
            progress_cb=progress_cb,
        )
        _emit_step(progress_cb, 7, "done")

        _emit_step(progress_cb, 8, "running")
        _emit_step(progress_cb, 8, "done")
        _emit(progress_cb, {"type": "done", "message": "Installation complete"})
    finally:
        if mounted:
            _cleanup_mount(mount_root)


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


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    repo_root = args.repo_root.resolve()

    if args.probe_json:
        payload = build_probe_payload(repo_root=repo_root)
        print(json.dumps(payload))
        return 0

    if args.wifi_scan:
        print(json.dumps(scan_wifi()))
        return 0

    if args.wifi_connect is not None:
        password = args.wifi_password
        if args.wifi_password_stdin:
            password = sys.stdin.readline().rstrip("\r\n")
        result = connect_wifi(args.wifi_connect, password)
        print(json.dumps(result))
        return 0 if result.get("ok") else 1

    config_path = args.apply_config or args.config
    if config_path is not None:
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
            if args.as_json:
                print(json.dumps(_serializable_plan(plan), indent=2))
            else:
                print(format_install_plan(plan), end="")
            return 0

        execute_install_plan(plan, dry_run=False)
        print("Veyra Linux installation complete. Reboot to enter Limine.")
        return 0

    catalog = load_app_catalog(repo_root)
    if args.dry_run:
        config = run_tui_wizard(catalog=catalog, dry_run=True)
        if config is None:
            return 0
        plan = build_install_plan(config=config, repo_root=repo_root, dry_run=True)
        if args.as_json:
            print(json.dumps(_serializable_plan(plan), indent=2))
        else:
            print(format_install_plan(plan), end="")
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


if __name__ == "__main__":
    raise SystemExit(main())
