from __future__ import annotations

import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

from cli.paths import (
    REPO_AGENTS_MD,
    REPO_AGENTS_SKILLS_DIR,
    agents_hub_dir,
    atomic_write_text,
    backup_path_for,
    format_command,
    split_dry_run,
    user_home,
)

SAND_MARKER_CONTENT = "enabled\n"
SAND_MARKER_LIMIT = 256 * 1024
SAND_STATUS_TIMEOUT = 5


def sand_root_dir() -> Path:
    return user_home() / ".sand"


def sand_agents_dir() -> Path:
    return sand_root_dir() / "agents"


def sand_marker_path() -> Path:
    return sand_agents_dir() / "veyra"


def find_sand_cli() -> Path | None:
    found = shutil.which("sand")
    if found:
        return Path(found)
    candidate = user_home() / ".local" / "bin" / "sand"
    if candidate.is_file() and os.access(candidate, os.X_OK):
        return candidate
    return None


def _read_regular_file_nofollow(path: Path) -> tuple[str | None, str | None]:
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        return None, None
    except OSError as exc:
        return None, f"Unable to inspect {path}: {exc}"
    if stat.S_ISLNK(st.st_mode):
        return None, f"Refusing symlinked marker: {path}"
    if not stat.S_ISREG(st.st_mode):
        return None, f"Expected regular file at {path}"
    if st.st_size > SAND_MARKER_LIMIT:
        return None, f"Conflicting oversized file at {path}"
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(path, flags)
    except OSError as exc:
        return None, f"Unable to read {path}: {exc}"
    with os.fdopen(fd, "rb") as handle:
        opened = os.fstat(handle.fileno())
        if opened.st_ino != st.st_ino or opened.st_dev != st.st_dev or not stat.S_ISREG(opened.st_mode):
            return None, f"Conflicting file state at {path}"
        if opened.st_size > SAND_MARKER_LIMIT:
            return None, f"Conflicting oversized file at {path}"
        raw = handle.read(SAND_MARKER_LIMIT + 1)
    if len(raw) > SAND_MARKER_LIMIT or b"\x00" in raw:
        return None, f"Conflicting binary content in {path}"
    try:
        return raw.decode("utf-8"), None
    except UnicodeDecodeError:
        return None, f"Conflicting non-UTF-8 content in {path}"


def inspect_sand_marker() -> tuple[str, str | None, str | None]:
    root = sand_root_dir()
    base = sand_agents_dir()
    marker = sand_marker_path()

    for directory in (root, base):
        try:
            st = os.lstat(directory)
        except FileNotFoundError:
            return "disabled", None, None
        except OSError as exc:
            return "conflict", f"Unable to inspect {directory}: {exc}", None
        if stat.S_ISLNK(st.st_mode):
            return "conflict", f"Refusing symlinked directory: {directory}", None
        if not stat.S_ISDIR(st.st_mode):
            return "conflict", f"Expected directory at {directory}", None

    content, error = _read_regular_file_nofollow(marker)
    if error is not None:
        return "conflict", error, None
    if content is None:
        return "disabled", None, None
    if content.strip() == "enabled":
        return "enabled", None, content
    return "conflict", f"Conflicting content in {marker}", content


def _ensure_private_dir(path: Path) -> str | None:
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        path.mkdir(mode=0o700)
        os.chmod(path, 0o700)
        st = os.lstat(path)
    if stat.S_ISLNK(st.st_mode):
        return f"Refusing symlinked directory: {path}"
    if not stat.S_ISDIR(st.st_mode):
        return f"Expected directory at {path}"
    return None


def _atomic_write_private_marker(path: Path, content: str) -> None:
    fd, tmp_name = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    tmp_path = Path(tmp_name)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        try:
            existing = os.lstat(path)
        except FileNotFoundError:
            existing = None
        if existing is not None and (stat.S_ISLNK(existing.st_mode) or not stat.S_ISREG(existing.st_mode)):
            raise OSError(f"Refusing non-regular marker path: {path}")
        os.replace(tmp_path, path)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)
        raise


def enable_sand_integration(*, dry_run: bool = False) -> int:
    marker = sand_marker_path()
    status, error, content = inspect_sand_marker()
    if status == "conflict":
        print(error or f"Sand integration conflict at {marker}", file=sys.stderr)
        return 1
    if status == "enabled" and content == SAND_MARKER_CONTENT:
        if dry_run:
            print(f"[dry-run] Sand integration already enabled ({marker})")
        else:
            print(f"Sand integration already enabled ({marker})")
        return 0
    if dry_run:
        print(f"[dry-run] write {marker}")
        return 0
    for directory in (sand_root_dir(), sand_agents_dir()):
        dir_error = _ensure_private_dir(directory)
        if dir_error:
            print(dir_error, file=sys.stderr)
            return 1
    try:
        _atomic_write_private_marker(marker, SAND_MARKER_CONTENT)
    except OSError as exc:
        print(f"Unable to enable Sand integration at {marker}: {exc}", file=sys.stderr)
        return 1
    print(f"Enabled Sand integration ({marker})")
    return 0


def disable_sand_integration(*, dry_run: bool = False) -> int:
    marker = sand_marker_path()
    status, error, _ = inspect_sand_marker()
    if status == "conflict":
        print(error or f"Sand integration conflict at {marker}", file=sys.stderr)
        return 1
    if status == "disabled":
        if dry_run:
            print(f"[dry-run] Sand integration already disabled ({marker})")
        else:
            print(f"Sand integration already disabled ({marker})")
        return 0
    if dry_run:
        print(f"[dry-run] remove {marker}")
        return 0
    try:
        st = os.lstat(marker)
    except FileNotFoundError:
        print(f"Sand integration already disabled ({marker})")
        return 0
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
        print(f"Refusing non-regular marker path: {marker}", file=sys.stderr)
        return 1
    marker.unlink()
    print(f"Disabled Sand integration ({marker})")
    return 0


def sand_integration_summary(*, query_runtime: bool = False) -> dict[str, Any]:
    marker = sand_marker_path()
    status, error, _ = inspect_sand_marker()
    cli_path = find_sand_cli()
    summary: dict[str, Any] = {
        "state": status,
        "enabled": status == "enabled",
        "marker": str(marker),
        "installed": cli_path is not None,
        "cli": str(cli_path) if cli_path else None,
    }
    if error:
        summary["error"] = error
    if query_runtime:
        if cli_path is None:
            summary["running"] = False
            summary["runtime_status"] = "unavailable"
        else:
            try:
                proc = subprocess.run(
                    [str(cli_path), "status"],
                    capture_output=True,
                    text=True,
                    timeout=SAND_STATUS_TIMEOUT,
                    check=False,
                )
                output = (proc.stdout or proc.stderr or "").strip()
                running = proc.returncode == 0 and "running" in output.lower()
                summary["running"] = running
                summary["runtime_status"] = output or ("running" if running else "stopped")
            except (OSError, subprocess.TimeoutExpired) as exc:
                summary["running"] = False
                summary["runtime_status"] = f"error: {exc}"
    return summary


def cmd_agents_sand(args: list[str]) -> int:
    action = args[0] if args else "status"
    rest = args[1:] if args else []

    if action == "enable":
        remaining, dry_run = split_dry_run(rest)
        if remaining:
            print("Usage: veyra agents sand enable [--dry-run]", file=sys.stderr)
            return 1
        return enable_sand_integration(dry_run=dry_run)

    if action == "disable":
        remaining, dry_run = split_dry_run(rest)
        if remaining:
            print("Usage: veyra agents sand disable [--dry-run]", file=sys.stderr)
            return 1
        return disable_sand_integration(dry_run=dry_run)

    if action == "status":
        as_json = False
        for token in rest:
            if token == "--json":
                as_json = True
            else:
                print(f"Unknown option: {token}", file=sys.stderr)
                return 1
        summary = sand_integration_summary(query_runtime=True)
        if as_json:
            print(json.dumps(summary, indent=2))
            return 0
        print(f"Integration: {summary['state']} ({summary['marker']})")
        if summary.get("error"):
            print(f"Error:       {summary['error']}")
        print(f"CLI:         {summary['cli'] or 'not found'}")
        print(f"Runtime:     {summary['runtime_status']}")
        return 0

    if action in ("open", "serve"):
        remaining, dry_run = split_dry_run(rest)
        if remaining:
            print(f"Usage: veyra agents sand {action} [--dry-run]", file=sys.stderr)
            return 1
        cli_path = find_sand_cli()
        if cli_path is None:
            print("Sand CLI not found on PATH or at ~/.local/bin/sand.", file=sys.stderr)
            return 1
        cmd = [str(cli_path), action]
        if dry_run:
            print(format_command(cmd))
            return 0
        proc = subprocess.run(cmd, check=False)
        return proc.returncode

    print(
        "Usage: veyra agents sand [status [--json] | enable [--dry-run] | "
        "disable [--dry-run] | open [--dry-run] | serve [--dry-run]]",
        file=sys.stderr,
    )
    return 1


def agent_link_specs(hub: Path) -> list[tuple[Path, Path, bool]]:
    home = user_home()
    agents_md = hub / "AGENTS.md"
    skills_dir = hub / "skills"
    return [
        (home / ".claude" / "CLAUDE.md", agents_md, False),
        (home / ".claude" / "skills", skills_dir, True),
        (home / ".codex" / "AGENTS.md", agents_md, False),
        (home / ".codex" / "skills", skills_dir, True),
        (home / ".agents" / "AGENTS.md", agents_md, False),
        (home / ".agents" / "skills", skills_dir, True),
    ]


def remove_path(path: Path) -> None:
    if path.is_symlink() or path.is_file():
        try:
            path.unlink()
        except PermissionError:
            path.rmdir()
    elif path.is_dir():
        shutil.rmtree(path)


def link_or_copy(target: Path, link_path: Path, *, is_dir: bool, dry_run: bool) -> str:
    if link_path.is_symlink():
        try:
            if link_path.resolve() == target.resolve():
                return "linked"
        except OSError:
            pass
        if dry_run:
            print(f"[dry-run] relink {link_path} -> {target}")
            return "linked"
        remove_path(link_path)
    elif link_path.exists():
        backup = backup_path_for(link_path)
        if dry_run:
            print(f"[dry-run] backup {link_path} -> {backup}")
            print(f"[dry-run] link {link_path} -> {target}")
            return "linked"
        if backup.exists() or backup.is_symlink():
            remove_path(backup)
        shutil.move(str(link_path), str(backup))
        print(f"Backed up {link_path} -> {backup}")
    elif dry_run:
        print(f"[dry-run] link {link_path} -> {target}")
        return "linked"

    link_path.parent.mkdir(parents=True, exist_ok=True)
    try:
        link_path.symlink_to(target, target_is_directory=is_dir)
        print(f"Linked {link_path} -> {target}")
        return "linked"
    except OSError:
        if os.name != "nt":
            raise
        if is_dir:
            shutil.copytree(target, link_path)
        else:
            atomic_write_text(link_path, target.read_text(encoding="utf-8"))
        print(f"Copied {link_path} <- {target}")
        return "copied"


def sync_agents_hub(*, dry_run: bool = False) -> int:
    repo_veyra_skill = REPO_AGENTS_SKILLS_DIR / "veyra" / "SKILL.md"
    if not REPO_AGENTS_MD.is_file():
        print(f"Missing source agents file: {REPO_AGENTS_MD}", file=sys.stderr)
        return 1
    if not repo_veyra_skill.is_file():
        print(f"Missing source veyra skill: {repo_veyra_skill}", file=sys.stderr)
        return 1

    hub = agents_hub_dir()
    hub_agents_md = hub / "AGENTS.md"
    hub_skills = hub / "skills"
    hub_veyra_skill = hub_skills / "veyra" / "SKILL.md"

    if not hub_agents_md.exists():
        if dry_run:
            print(f"[dry-run] create {hub_agents_md}")
        else:
            atomic_write_text(hub_agents_md, REPO_AGENTS_MD.read_text(encoding="utf-8"))
            print(f"Created {hub_agents_md}")

    if dry_run:
        print(f"[dry-run] sync {hub_veyra_skill}")
    else:
        hub_skills.mkdir(parents=True, exist_ok=True)
        atomic_write_text(hub_veyra_skill, repo_veyra_skill.read_text(encoding="utf-8"))
        print(f"Synced {hub_veyra_skill}")

    for link_path, target_path, is_dir in agent_link_specs(hub):
        link_or_copy(target_path, link_path, is_dir=is_dir, dry_run=dry_run)
    return 0


def parse_skill_frontmatter(skill_md: Path) -> tuple[str, str]:
    name = skill_md.parent.name
    description = ""
    lines = skill_md.read_text(encoding="utf-8").splitlines()
    if len(lines) >= 3 and lines[0].strip() == "---":
        for line in lines[1:]:
            stripped = line.strip()
            if stripped == "---":
                break
            if ":" in line:
                key, raw_val = line.split(":", 1)
                key = key.strip()
                val = raw_val.strip().strip('"').strip("'")
                if key == "name" and val:
                    name = val
                elif key == "description":
                    description = val
    return name, description


def agent_link_status(link_path: Path, target: Path, *, is_dir: bool) -> str:
    if link_path.is_symlink():
        try:
            if link_path.resolve() == target.resolve():
                return "linked"
        except OSError:
            pass
        return "conflict"
    if not link_path.exists():
        return "missing"
    if is_dir:
        if link_path.is_dir() and (link_path / "veyra" / "SKILL.md").is_file():
            return "copied"
        return "conflict"
    if link_path.is_file() and target.is_file() and link_path.read_bytes() == target.read_bytes():
        return "copied"
    return "conflict"


def cmd_agents(args: list[str]) -> int:
    action = args[0] if args else "list"
    rest = args[1:] if args else []

    if action == "sync":
        remaining, dry_run = split_dry_run(rest)
        if remaining:
            print("Usage: veyra agents sync [--dry-run]", file=sys.stderr)
            return 1
        return sync_agents_hub(dry_run=dry_run)

    if action == "sand":
        return cmd_agents_sand(rest)

    if action == "list":
        as_json = False
        for token in rest:
            if token == "--json":
                as_json = True
            else:
                print(f"Unknown option: {token}", file=sys.stderr)
                return 1
        hub = agents_hub_dir()
        agents_md = hub / "AGENTS.md"
        skills_dir = hub / "skills"
        skills: list[dict[str, str]] = []
        if skills_dir.is_dir():
            for skill_md in sorted(skills_dir.glob("*/SKILL.md")):
                name, description = parse_skill_frontmatter(skill_md)
                skills.append(
                    {
                        "name": name,
                        "description": description,
                        "path": str(skill_md),
                    }
                )
        links: list[dict[str, str]] = []
        for link_path, target, is_dir in agent_link_specs(hub):
            links.append(
                {
                    "path": str(link_path),
                    "target": str(target),
                    "status": agent_link_status(link_path, target, is_dir=is_dir),
                }
            )
        sand = sand_integration_summary()
        payload = {
            "hub": str(hub),
            "agents_md": str(agents_md),
            "agents_md_exists": agents_md.is_file(),
            "skills_dir": str(skills_dir),
            "skills": skills,
            "links": links,
            "sand": sand,
        }
        if as_json:
            print(json.dumps(payload, indent=2))
            return 0
        print(f"Hub:       {hub}")
        print(f"AGENTS.md: {'present' if agents_md.is_file() else 'missing'} ({agents_md})")
        print("Skills:")
        if not skills:
            print("  (none)")
        else:
            for item in skills:
                print(f"  {item['name']:<16} {item['description']}")
        print("Links:")
        for item in links:
            print(f"  [{item['status']:<8}] {item['path']} -> {item['target']}")
        cli_note = sand["cli"] if sand["installed"] else "not found"
        print("Sand:")
        print(f"  [{sand['state']:<8}] {sand['marker']} (cli: {cli_note})")
        if sand.get("error"):
            print(f"  error: {sand['error']}")
        return 0

    print(
        "Usage: veyra agents [list [--json] | sync [--dry-run] | "
        "sand [status|enable|disable|open|serve]]",
        file=sys.stderr,
    )
    return 1
