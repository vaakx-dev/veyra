from __future__ import annotations

import re
import shutil
import subprocess
import sys

from cli.paths import (
    CATALOG_PATH,
    DEFAULT_CONFIG_DIR,
    PACKAGES_PATH,
    REPO_ROOT,
    load_json,
    user_config_dir,
)
from cli.system_deploy import DESKTOP_DEPLOY_FILES
from cli.theme import GENERATED_THEME_FILES

DOCTOR_BINARIES: tuple[str, ...] = (
    "niri",
    "qs",
    "quickshell",
    "ghostty",
    "fish",
    "micro",
    "snapper",
    "limine",
    "pacman",
    "paru",
    "yay",
    "npm",
)


def check_quickshell_qt() -> None:
    binary = shutil.which("qs") or shutil.which("quickshell")
    if not binary:
        return
    try:
        result = subprocess.run(
            [binary, "-v", "--version"],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        print("  [warn] Could not query Quickshell's Qt version")
        return
    match = re.search(
        r"^Qt:\s*([\d.]+)\s+\(built against ([\d.]+)\)",
        result.stdout + "\n" + result.stderr,
        re.MULTILINE,
    )
    if result.returncode or not match:
        print("  [warn] Could not determine Quickshell's Qt version")
        return
    runtime, built = match.groups()
    if runtime == built:
        print(f"  [ok]   Quickshell matches Qt {runtime}")
    else:
        print(
            f"  [warn] Quickshell built against Qt {built}, running Qt {runtime}. "
            "Update or rebuild Quickshell."
        )


def _check_repo_json() -> bool:
    ok = True
    print("Repo JSON defaults:")
    targets = (
        ("theme.json", DEFAULT_CONFIG_DIR / "theme.json"),
        ("config.json", DEFAULT_CONFIG_DIR / "config.json"),
        ("catalog.json", CATALOG_PATH),
        ("micro/settings.json", REPO_ROOT / "desktop" / "micro" / "settings.json"),
    )
    for label, path in targets:
        try:
            load_json(path)
            print(f"  [ok]   {label} ({path})")
        except Exception as exc:
            print(f"  [fail] {label}: {exc}")
            ok = False
    return ok


def _check_repo_files() -> bool:
    ok = True
    print("\nRepo files:")
    for repo_rel, _ in DESKTOP_DEPLOY_FILES:
        path = REPO_ROOT / repo_rel
        if path.is_file():
            print(f"  [ok]   {repo_rel}")
        else:
            print(f"  [fail] {repo_rel} missing ({path})")
            ok = False

    if PACKAGES_PATH.is_file():
        pkgs = [
            line.strip()
            for line in PACKAGES_PATH.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.strip().startswith("#")
        ]
        print(f"  [ok]   base/packages.txt ({len(pkgs)} packages)")
    else:
        print(f"  [fail] base/packages.txt missing ({PACKAGES_PATH})")
        ok = False
    return ok


def _check_user_overrides() -> bool:
    ok = True
    target_dir = user_config_dir()
    print("\nUser overrides:")
    for filename in ("theme.json", "config.json"):
        user_file = target_dir / filename
        if not user_file.is_file():
            print(f"  [ok]   {filename} (using defaults)")
            continue
        try:
            load_json(user_file)
            print(f"  [ok]   {filename} ({user_file})")
        except Exception as exc:
            print(f"  [fail] {filename} ({user_file}): {exc}")
            ok = False

    print("\nGenerated theme fragments:")
    for fragment in GENERATED_THEME_FILES:
        frag_path = target_dir / fragment
        if frag_path.is_file():
            print(f"  [ok]   {fragment} ({frag_path})")
        else:
            print(f"  [warn] {fragment} not generated yet (run 'veyra theme sync')")
    return ok


def cmd_doctor(args: list[str]) -> int:
    if args:
        print("Usage: veyra doctor", file=sys.stderr)
        return 1

    print("Veyra Doctor\n")
    ok = _check_repo_json()
    ok = _check_repo_files() and ok
    ok = _check_user_overrides() and ok

    print("\nRuntime binaries:")
    for binary in DOCTOR_BINARIES:
        found = shutil.which(binary)
        tag = "[ok]  " if found else "[miss]"
        suffix = f" ({found})" if found else ""
        print(f"  {tag} {binary}{suffix}")
    check_quickshell_qt()
    return 0 if ok else 1
