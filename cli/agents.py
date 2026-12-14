from __future__ import annotations

import sys

from cli.agents_hub import (
    agent_link_specs,
    agent_link_status,
    cmd_agents_list,
    collect_agents_status,
    link_or_copy,
    parse_skill_frontmatter,
    remove_path,
    sync_agents_hub,
)
from cli.agents_sand import (
    SAND_MARKER_CONTENT,
    SAND_MARKER_LIMIT,
    SAND_STATUS_TIMEOUT,
    cmd_agents_sand,
    disable_sand_integration,
    enable_sand_integration,
    find_sand_cli,
    inspect_sand_marker,
    sand_agents_dir,
    sand_integration_summary,
    sand_marker_path,
    sand_root_dir,
)
from cli.paths import split_dry_run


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
        return cmd_agents_list(rest)

    print(
        "Usage: veyra agents [list [--json] | sync [--dry-run] | "
        "sand [status|enable|disable|open|serve]]",
        file=sys.stderr,
    )
    return 1
