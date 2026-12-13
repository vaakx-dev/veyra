from __future__ import annotations

import sys
from collections.abc import Callable

from cli.agents import cmd_agents
from cli.apps import cmd_apps
from cli.config import cmd_config
from cli.preferences import cmd_preferences
from cli.session import cmd_session
from cli.snapshot import cmd_snapshot
from cli.space import cmd_space
from cli.system import cmd_apply, cmd_doctor, cmd_lock, cmd_request, cmd_update
from cli.theme import cmd_theme


def usage() -> str:
    return (
        "Usage: veyra <command> [args]\n\n"
        "Commands:\n"
        "  apps [list|info|install|remove]          Manage opt-in apps from catalog.json\n"
        "  theme [show|path|presets|preset|set|reset|sync]\n"
        "                                           Manage theme presets, overrides, and sync\n"
        "  config [show|path|presets|preset|set|reset]\n"
        "                                           Manage layout presets and config.json overrides\n"
        "  preferences inspect                      List supported desktop settings\n"
        "  session                                  Run signed-in desktop jobs\n"
        "  apply [--dry-run]                        Deploy Veyra configs, agents, and theme\n"
        "  agents [list|sync|sand]                  Manage central AGENTS.md, shared skills, and Sand\n"
        "  request /absolute/program [args...]      Request administrator approval in the bar\n"
        "  lock                                     Lock session via Quickshell IPC\n"
        "  update [--dry-run]                       Pull latest repo and re-sync theme\n"
        "  space [list|create|start|stop|destroy|attach|exec|screenshot|input|clipboard]\n"
        "                                           Manage isolated headless Agent Spaces\n"
        "  snapshot [list|create|rollback|delete]   Manage Btrfs Snapper snapshots (root/home)\n"
        "  doctor                                   Check repo files, JSON, theme, and binaries\n"
        "  help                                     Show this help message"
    )


def cmd_help(_args: list[str]) -> int:
    print(usage())
    return 0


COMMANDS: dict[str, Callable[[list[str]], int]] = {
    "apps": cmd_apps,
    "theme": cmd_theme,
    "config": cmd_config,
    "preferences": cmd_preferences,
    "session": cmd_session,
    "apply": cmd_apply,
    "agents": cmd_agents,
    "lock": cmd_lock,
    "request": cmd_request,
    "update": cmd_update,
    "space": cmd_space,
    "snapshot": cmd_snapshot,
    "doctor": cmd_doctor,
    "help": cmd_help,
    "-h": cmd_help,
    "--help": cmd_help,
}


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if not args:
        return cmd_help([])
    handler = COMMANDS.get(args[0])
    if not handler:
        print(f"Unknown command: {args[0]}\n", file=sys.stderr)
        cmd_help([])
        return 1
    return handler(args[1:])
