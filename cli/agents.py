from __future__ import annotations

import json
import os
import shutil
import sys
from pathlib import Path

from cli.paths import (
    REPO_AGENTS_MD,
    REPO_AGENTS_SKILLS_DIR,
    agents_hub_dir,
    atomic_write_text,
    backup_path_for,
    split_dry_run,
    user_home,
)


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
        payload = {
            "hub": str(hub),
            "agents_md": str(agents_md),
            "agents_md_exists": agents_md.is_file(),
            "skills_dir": str(skills_dir),
            "skills": skills,
            "links": links,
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
        return 0

    print("Usage: veyra agents [list [--json] | sync [--dry-run]]", file=sys.stderr)
    return 1
