from __future__ import annotations

import re
import subprocess
import tempfile
from pathlib import Path
from typing import Callable

from installer.runner import ProgressCallback, _emit, _run_logged

LOCAL_REPO_DIR = Path("/opt/veyra/repo")
LOCAL_REPO_DB_NAME = "veyra-local.db.tar.gz"
DEFAULT_PARALLEL_DOWNLOADS = 10
DEFAULT_MIRRORS: tuple[str, ...] = (
    "Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch",
    "Server = https://fastly.mirror.pkgbuild.com/$repo/os/$arch",
    "Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch",
)


def enable_multilib_in_pacman_conf(pacman_conf_text: str) -> str:
    lines = pacman_conf_text.splitlines()
    out: list[str] = []
    idx = 0
    already_enabled = any(line.strip() == "[multilib]" for line in lines)
    if already_enabled:
        return pacman_conf_text

    while idx < len(lines):
        if re.match(r"^\s*#\s*\[multilib\]\s*$", lines[idx]):
            out.append("[multilib]")
            if idx + 1 < len(lines) and re.match(r"^\s*#\s*Include\s*=", lines[idx + 1]):
                out.append(re.sub(r"^\s*#\s*", "", lines[idx + 1]))
                idx += 2
                continue
            idx += 1
            continue
        out.append(lines[idx])
        idx += 1

    return "\n".join(out) + "\n"


def set_pacman_parallel_downloads(
    pacman_conf_text: str,
    count: int = DEFAULT_PARALLEL_DOWNLOADS,
) -> str:
    lines = pacman_conf_text.splitlines()
    out: list[str] = []
    replaced = False
    for line in lines:
        if not replaced and re.match(r"^\s*#?\s*ParallelDownloads\s*=", line):
            out.append(f"ParallelDownloads = {count}")
            replaced = True
            continue
        out.append(line)

    if not replaced:
        inserted = False
        with_insert: list[str] = []
        for line in out:
            with_insert.append(line)
            if not inserted and line.strip() == "[options]":
                with_insert.append(f"ParallelDownloads = {count}")
                inserted = True
        if not inserted:
            with_insert.append(f"ParallelDownloads = {count}")
        out = with_insert

    return "\n".join(out) + "\n"


def set_pacman_disable_download_timeout(pacman_conf_text: str) -> str:
    lines = pacman_conf_text.splitlines()
    out: list[str] = []
    replaced = False
    for line in lines:
        if not replaced and re.match(r"^\s*#?\s*DisableDownloadTimeout\s*$", line):
            out.append("DisableDownloadTimeout")
            replaced = True
            continue
        out.append(line)

    if not replaced:
        inserted = False
        with_insert: list[str] = []
        for line in out:
            with_insert.append(line)
            if not inserted and line.strip() == "[options]":
                with_insert.append("DisableDownloadTimeout")
                inserted = True
        if not inserted:
            with_insert.append("DisableDownloadTimeout")
        out = with_insert

    return "\n".join(out) + "\n"


def build_pacstrap_pacman_conf(
    base_conf_text: str,
    repo_dir: Path | None = LOCAL_REPO_DIR,
    parallel_downloads: int = DEFAULT_PARALLEL_DOWNLOADS,
) -> str:
    updated = enable_multilib_in_pacman_conf(base_conf_text)
    updated = set_pacman_parallel_downloads(updated, parallel_downloads)
    updated = set_pacman_disable_download_timeout(updated)
    if repo_dir is None or "[veyra-local]" in updated:
        return updated
    section = (
        "\n[veyra-local]\n"
        "SigLevel = Optional TrustAll\n"
        f"Server = file://{repo_dir.as_posix()}\n"
    )
    return updated.rstrip("\n") + "\n" + section


def _ensure_mirrorlist(
    mirrorlist_path: Path | None = None,
    progress_cb: ProgressCallback | None = None,
) -> bool:
    target = Path("/etc/pacman.d/mirrorlist") if mirrorlist_path is None else mirrorlist_path
    active_re = re.compile(r"^\s*Server\s*=\s*\S+")
    if target.is_file():
        content = target.read_text(encoding="utf-8", errors="replace")
        if any(active_re.match(line) for line in content.splitlines()):
            return False
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text("\n".join(DEFAULT_MIRRORS) + "\n", encoding="utf-8")
    _emit(progress_cb, {"type": "log", "line": f"Configured fallback Arch mirrors in {target}"})
    return True


def _ensure_pacman_keyring(
    progress_cb: ProgressCallback | None = None,
    pubring_path: Path | None = None,
    run_fn: Callable[..., None] = _run_logged,
) -> bool:
    target = Path("/etc/pacman.d/gnupg/pubring.gpg") if pubring_path is None else pubring_path
    if target.is_file():
        return False
    _emit(progress_cb, {"type": "log", "line": "Initializing host pacman keyring..."})
    run_fn(["pacman-key", "--init"], progress_cb=progress_cb)
    run_fn(["pacman-key", "--populate", "archlinux"], progress_cb=progress_cb)
    return True


def _configure_target_pacman_conf(mount_root: str) -> None:
    pacman_conf_path = Path(mount_root) / "etc" / "pacman.conf"
    if not pacman_conf_path.is_file():
        return
    original = pacman_conf_path.read_text(encoding="utf-8")
    updated = enable_multilib_in_pacman_conf(original)
    updated = set_pacman_parallel_downloads(updated, DEFAULT_PARALLEL_DOWNLOADS)
    updated = set_pacman_disable_download_timeout(updated)
    if updated != original:
        pacman_conf_path.write_text(updated, encoding="utf-8")


def _missing_pacman_packages(mount_root: str, packages: list[str]) -> list[str]:
    missing: list[str] = []
    for pkg in packages:
        probe = subprocess.run(
            ["arch-chroot", mount_root, "pacman", "-T", pkg],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            check=False,
        )
        if probe.returncode != 0:
            missing.append(pkg)
    return missing


def _run_pacman_with_retry(
    mount_root: str,
    packages: list[str],
    progress_cb: ProgressCallback | None = None,
    timeout: float | None = None,
) -> None:
    cmd = ["arch-chroot", mount_root, "pacman", "-Sy", "--needed", "--noconfirm", *packages]
    try:
        _run_logged(cmd, progress_cb=progress_cb, timeout=timeout)
    except RuntimeError:
        db_lock = Path(mount_root) / "var" / "lib" / "pacman" / "db.lck"
        if db_lock.exists():
            db_lock.unlink()
        _emit(progress_cb, {"type": "log", "line": "Retrying pacman download once..."})
        _run_logged(cmd, progress_cb=progress_cb, timeout=timeout)


def run_pacstrap(
    mount_root: str,
    packages: list[str],
    local_repo_dir: Path,
    progress_cb: ProgressCallback | None = None,
) -> None:
    local_repo_db = local_repo_dir / LOCAL_REPO_DB_NAME
    temp_pacman_conf: Path | None = None
    try:
        host_conf = Path("/etc/pacman.conf")
        base_text = host_conf.read_text(encoding="utf-8") if host_conf.is_file() else ""
        repo_dir_arg = local_repo_dir if local_repo_db.is_file() else None
        conf_text = build_pacstrap_pacman_conf(base_text, repo_dir=repo_dir_arg)
        with tempfile.NamedTemporaryFile(mode="w", suffix=".conf", delete=False, encoding="utf-8") as tmp:
            tmp.write(conf_text)
            temp_pacman_conf = Path(tmp.name)
        pacstrap_cmd = ["pacstrap", "-K", "-C", str(temp_pacman_conf), mount_root, *packages]
        _run_logged(pacstrap_cmd, progress_cb=progress_cb)
    finally:
        if temp_pacman_conf is not None and temp_pacman_conf.exists():
            temp_pacman_conf.unlink()
