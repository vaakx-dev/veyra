from __future__ import annotations

import json
import os
import shlex
import tempfile
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG_DIR = REPO_ROOT / "config" / "veyra"
CATALOG_PATH = REPO_ROOT / "apps" / "catalog.json"
PACKAGES_PATH = REPO_ROOT / "base" / "packages.txt"
REPO_AGENTS_DIR = REPO_ROOT / "agents"
REPO_AGENTS_MD = REPO_AGENTS_DIR / "AGENTS.md"
REPO_AGENTS_SKILLS_DIR = REPO_AGENTS_DIR / "skills"


def user_home() -> Path:
    home = os.environ.get("HOME")
    if home:
        return Path(home).expanduser()
    return Path.home()


def xdg_config_home() -> Path:
    xdg = os.environ.get("XDG_CONFIG_HOME")
    if xdg:
        return Path(xdg).expanduser()
    return user_home() / ".config"


def user_config_dir() -> Path:
    override = os.environ.get("VEYRA_CONFIG_DIR")
    if override:
        return Path(override).expanduser()
    return xdg_config_home() / "veyra"


def agents_hub_dir() -> Path:
    return user_config_dir() / "agents"


def backup_path_for(target: Path) -> Path:
    return target.with_name(f"{target.name}.bak")


def load_json(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as handle:
        return json.load(handle)


def atomic_write_text(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp_path, path)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)
        raise


def atomic_write_json(path: Path, data: dict[str, Any]) -> None:
    atomic_write_text(path, json.dumps(data, indent=2) + "\n")


def deep_merge(base: dict[str, Any], override: dict[str, Any]) -> dict[str, Any]:
    result = dict(base)
    for key, value in override.items():
        if isinstance(value, dict) and isinstance(result.get(key), dict):
            result[key] = deep_merge(result[key], value)
        else:
            result[key] = value
    return result


def load_resolved(filename: str) -> dict[str, Any]:
    data = load_json(DEFAULT_CONFIG_DIR / filename)
    user_file = user_config_dir() / filename
    if user_file.is_file():
        data = deep_merge(data, load_json(user_file))
    return data


def load_user_override(filename: str) -> dict[str, Any]:
    user_file = user_config_dir() / filename
    if user_file.is_file():
        return load_json(user_file)
    return {}


def parse_typed_value(raw: str) -> Any:
    lowered = raw.lower()
    if lowered == "true":
        return True
    if lowered == "false":
        return False
    try:
        return int(raw)
    except ValueError:
        pass
    try:
        return float(raw)
    except ValueError:
        return raw


def set_nested_key(data: dict[str, Any], dotted_key: str, value: Any) -> dict[str, Any]:
    parts = [part for part in dotted_key.split(".") if part]
    if not parts or len(parts) != len(dotted_key.split(".")):
        raise ValueError(f"Invalid key path: {dotted_key}")
    result = json.loads(json.dumps(data))
    cursor = result
    for part in parts[:-1]:
        existing = cursor.get(part)
        if not isinstance(existing, dict):
            existing = {}
            cursor[part] = existing
        cursor = existing
    cursor[parts[-1]] = value
    return result


def format_command(cmd: list[str]) -> str:
    return " ".join(shlex.quote(part) for part in cmd)


def split_dry_run(args: list[str]) -> tuple[list[str], bool]:
    dry_run = False
    remaining: list[str] = []
    for arg in args:
        if arg == "--dry-run":
            dry_run = True
        else:
            remaining.append(arg)
    return remaining, dry_run
