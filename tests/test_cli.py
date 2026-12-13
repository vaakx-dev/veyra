from __future__ import annotations

import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
CLI_PATH = REPO_ROOT / "cli" / "veyra"


class VeyraCliTestCase(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.home_dir = Path(self._tmp.name) / "home"
        self.xdg_config_home = Path(self._tmp.name) / "xdg-config"
        self.home_dir.mkdir(parents=True, exist_ok=True)
        self.xdg_config_home.mkdir(parents=True, exist_ok=True)
        self.user_veyra_dir = self.xdg_config_home / "veyra"

    def test_input_settings_generate_existing_defaults_and_allow_changes(self) -> None:
        fragment = self.user_veyra_dir / "niri-input.kdl"
        self.run_cli("config", "set", "input.natural", "false")
        self.run_cli("config", "set", "input.repeatRate", "50")
        self.run_cli("config", "set", "input.pointerSpeed", "75")
        self.run_cli("apply")
        content = fragment.read_text()
        self.assertNotIn("natural-scroll", content)
        self.assertIn("repeat-rate 50", content)
        self.assertIn("accel-speed 0.50", content)
        self.run_cli("config", "reset")
        self.assertIn("natural-scroll", fragment.read_text())
        self.assertIn("repeat-rate 35", fragment.read_text())

    def test_display_defaults_cover_unused_ports_and_preserve_user_priority(self) -> None:
        from cli.system import display_defaults

        drm = self.home_dir / "drm"
        for port in ("card0-eDP-1", "card1-DP-2", "card2-DP-2", "not-a-display"):
            entry = drm / port
            entry.mkdir(parents=True)
            (entry / "status").write_text("disconnected")
        self.assertEqual(display_defaults(drm), 'output "DP-2" { scale 1; }\noutput "eDP-1" { scale 1; }\n')
        config = (REPO_ROOT / "desktop/niri/config.kdl").read_text()
        self.assertLess(config.index("veyra/niri.kdl"), config.index("veyra/niri-displays.kdl"))

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def run_cli(
        self,
        *args: str,
        extra_env: dict[str, str] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        env.pop("VEYRA_CONFIG_DIR", None)
        env["HOME"] = str(self.home_dir)
        env["XDG_CONFIG_HOME"] = str(self.xdg_config_home)
        env["VEYRA_SKIP_GSETTINGS"] = "1"
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            [sys.executable, str(CLI_PATH), *args],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )

    def test_apps_list_and_info(self) -> None:
        listed = self.run_cli("apps", "list")
        self.assertEqual(listed.returncode, 0, listed.stderr)
        self.assertIn("helix", listed.stdout)
        self.assertIn("claude-code", listed.stdout)
        self.assertIn("magpie", listed.stdout)
        self.assertIn("placeholder", listed.stdout)

        info = self.run_cli("apps", "info", "helix")
        self.assertEqual(info.returncode, 0, info.stderr)
        self.assertIn("ID:          helix", info.stdout)
        self.assertIn("Method:      pacman", info.stdout)
        self.assertIn("Package:     helix", info.stdout)

        unknown = self.run_cli("apps", "info", "does-not-exist")
        self.assertNotEqual(unknown.returncode, 0)

    def test_apps_install_and_remove_dry_run_and_placeholder(self) -> None:
        pacman_install = self.run_cli("apps", "install", "helix", "--dry-run")
        self.assertEqual(pacman_install.returncode, 0, pacman_install.stderr)
        self.assertIn("sudo pacman -S --needed helix", pacman_install.stdout)

        aur_install = self.run_cli("apps", "install", "vscode", "--dry-run")
        self.assertEqual(aur_install.returncode, 0, aur_install.stderr)
        self.assertRegex(aur_install.stdout, r"(paru|yay) -S --needed visual-studio-code-bin")

        script_install = self.run_cli("apps", "install", "agy", "--dry-run")
        self.assertEqual(script_install.returncode, 0, script_install.stderr)
        self.assertIn("https://antigravity.google/cli/install.sh", script_install.stdout)

        npm_install = self.run_cli("apps", "install", "claude-code", "codex", "--dry-run")
        self.assertEqual(npm_install.returncode, 0, npm_install.stderr)
        self.assertIn("npm install -g @anthropic-ai/claude-code", npm_install.stdout)
        self.assertIn("npm install -g @openai/codex", npm_install.stdout)

        remove_dry = self.run_cli("apps", "remove", "helix", "vscode", "codex", "--dry-run")
        self.assertEqual(remove_dry.returncode, 0, remove_dry.stderr)
        self.assertIn("sudo pacman -Rns helix", remove_dry.stdout)
        self.assertRegex(remove_dry.stdout, r"(paru|yay) -Rns visual-studio-code-bin")
        self.assertIn("npm uninstall -g @openai/codex", remove_dry.stdout)

        remove_script = self.run_cli("apps", "remove", "agy", "--dry-run")
        self.assertNotEqual(remove_script.returncode, 0)
        self.assertIn("must be removed manually", remove_script.stderr)

        magpie = self.run_cli("apps", "install", "magpie", "--dry-run")
        self.assertNotEqual(magpie.returncode, 0)
        self.assertIn("Magpie", magpie.stderr)

    def test_theme_presets_set_reset_and_sync_preserves_overrides(self) -> None:
        presets = self.run_cli("theme", "presets")
        self.assertEqual(presets.returncode, 0, presets.stderr)
        for name in ("monochrome-dark", "veyra-dim", "monochrome-light", "slate", "warm-mono"):
            self.assertIn(name, presets.stdout)

        self.user_veyra_dir.mkdir(parents=True, exist_ok=True)
        override_files = {
            self.user_veyra_dir / "niri.kdl": "layout { gaps 4; }\n",
            self.user_veyra_dir / "ghostty.conf": "window-padding-x = 8\n",
            self.user_veyra_dir / "fish.fish": "set -g veyra_custom 1\n",
        }
        for path, content in override_files.items():
            path.write_text(content, encoding="utf-8")

        applied = self.run_cli("theme", "preset", "monochrome-light")
        self.assertEqual(applied.returncode, 0, applied.stderr)

        shown = self.run_cli("theme", "show")
        self.assertEqual(shown.returncode, 0, shown.stderr)
        theme_data = json.loads(shown.stdout)
        self.assertEqual(theme_data["mode"], "light")
        self.assertEqual(theme_data["colors"]["bg"], "#f5f5f3")
        self.assertEqual(theme_data["colors"]["canvas"], "#f5f5f3")
        self.assertEqual(theme_data["colors"]["surface"], "#ebebe9")
        self.assertEqual(theme_data["colors"]["surfaceAlt"], "#e0e0dd")
        self.assertEqual(theme_data["colors"]["fg"], "#181818")
        self.assertEqual(theme_data["colors"]["accent"], "#232322")
        self.assertEqual(theme_data["colors"]["onAccent"], "#ffffff")

        set_gap = self.run_cli("theme", "set", "metrics.gap", "12")
        self.assertEqual(set_gap.returncode, 0, set_gap.stderr)
        set_bg = self.run_cli("theme", "set", "colors.bg", "#fafafa")
        self.assertEqual(set_bg.returncode, 0, set_bg.stderr)

        synced = self.run_cli("theme", "sync")
        self.assertEqual(synced.returncode, 0, synced.stderr)

        ghostty_theme = (self.user_veyra_dir / "ghostty-theme").read_text(encoding="utf-8")
        self.assertIn("background = fafafa", ghostty_theme)
        self.assertNotIn("background = #", ghostty_theme)
        self.assertIn("foreground = 181818", ghostty_theme)
        self.assertIn("cursor-color = 181818", ghostty_theme)
        self.assertIn("selection-background = 232322", ghostty_theme)
        self.assertIn("selection-foreground = ffffff", ghostty_theme)
        self.assertIn("palette = 0=e0e0dd", ghostty_theme)

        niri_theme = (self.user_veyra_dir / "niri-theme.kdl").read_text(encoding="utf-8")
        self.assertIn("gaps 12", niri_theme)
        self.assertIn("geometry-corner-radius 6", niri_theme)
        self.assertIn('active-color "#787878"', niri_theme)

        fish_theme = (self.user_veyra_dir / "fish-theme.fish").read_text(encoding="utf-8")
        self.assertIn("set -g fish_color_normal 181818", fish_theme)
        self.assertIn("set -g veyra_prompt_pwd_color 595959", fish_theme)

        for path, expected in override_files.items():
            self.assertEqual(path.read_text(encoding="utf-8"), expected)

        reset = self.run_cli("theme", "reset")
        self.assertEqual(reset.returncode, 0, reset.stderr)
        self.assertFalse((self.user_veyra_dir / "theme.json").exists())
        after_reset = json.loads(self.run_cli("theme", "show").stdout)
        self.assertEqual(after_reset["mode"], "dim")
        self.assertEqual(after_reset["colors"]["bg"], "#222325")
        self.assertEqual(after_reset["colors"]["surface"], "#2c2d30")
        self.assertEqual(after_reset["colors"]["surfaceAlt"], "#37383c")
        self.assertEqual(after_reset["colors"]["fg"], "#f1f1f1")
        self.assertEqual(after_reset["colors"]["accent"], "#eeeeec")
        self.assertEqual(after_reset["colors"]["onAccent"], "#161616")
        self.assertEqual(after_reset["colors"]["fgMuted"], "#bdbcbe")
        self.assertEqual(after_reset["metrics"]["radius"], 6)
        self.assertEqual(after_reset["metrics"]["radiusControl"], 4)
        self.assertEqual(after_reset["metrics"]["radiusInner"], 3)
        self.assertEqual(after_reset["motion"]["motionMs"], 120)

    def test_dim_restores_palette_without_changing_motion(self) -> None:
        self.assertEqual(self.run_cli("theme", "set", "motion.motionMs", "0").returncode, 0)
        for name in ("monochrome-dark", "veyra-dim"):
            self.assertEqual(self.run_cli("theme", "preset", name).returncode, 0)
        theme = json.loads(self.run_cli("theme", "show").stdout)
        self.assertEqual(theme["mode"], "dim")
        self.assertEqual(theme["colors"]["bg"], "#222325")
        self.assertEqual(theme["motion"]["motionMs"], 0)

    def test_config_set_types_and_reset(self) -> None:
        self.assertEqual(self.run_cli("config", "set", "bar.enabled", "false").returncode, 0)
        self.assertEqual(self.run_cli("config", "set", "bar.height", "40").returncode, 0)
        self.assertEqual(self.run_cli("config", "set", "bar.position", "bottom").returncode, 0)
        self.assertEqual(self.run_cli("config", "set", "osd.scale", "1.25").returncode, 0)

        shown = self.run_cli("config", "show")
        self.assertEqual(shown.returncode, 0, shown.stderr)
        cfg = json.loads(shown.stdout)
        self.assertIs(cfg["bar"]["enabled"], False)
        self.assertEqual(cfg["bar"]["height"], 40)
        self.assertEqual(cfg["bar"]["position"], "bottom")
        self.assertEqual(cfg["osd"]["scale"], 1.25)

        reset = self.run_cli("config", "reset")
        self.assertEqual(reset.returncode, 0, reset.stderr)
        self.assertFalse((self.user_veyra_dir / "config.json").exists())
        after_reset = json.loads(self.run_cli("config", "show").stdout)
        self.assertIs(after_reset["bar"]["enabled"], True)
        self.assertEqual(after_reset["bar"]["height"], 30)
        self.assertIs(after_reset["bar"]["minimal"], True)
        self.assertIs(after_reset["bar"]["showWindowTitle"], False)
        self.assertEqual(after_reset["bar"]["position"], "top")
        self.assertEqual(after_reset["launcher"]["terminal"], "ghostty")
        self.assertEqual(after_reset["greeter"]["session"], "niri")
        self.assertEqual(after_reset["greeter"]["fallbackSession"], "ghostty")

    def test_config_presets_and_preset_application(self) -> None:
        listed = self.run_cli("config", "presets")
        self.assertEqual(listed.returncode, 0, listed.stderr)
        for name in ("compact", "balanced", "spacious"):
            self.assertIn(name, listed.stdout)

        compact = self.run_cli("config", "preset", "compact")
        self.assertEqual(compact.returncode, 0, compact.stderr)

        cfg_compact = json.loads(self.run_cli("config", "show").stdout)
        theme_compact = json.loads(self.run_cli("theme", "show").stdout)
        self.assertEqual(cfg_compact["bar"]["height"], 28)
        self.assertEqual(cfg_compact["bar"]["margin"], 4)
        self.assertEqual(theme_compact["metrics"]["gap"], 4)
        self.assertEqual(theme_compact["metrics"]["radiusMd"], 4)
        self.assertEqual(theme_compact["typography"]["sizeMd"], 12)

        niri_theme = (self.user_veyra_dir / "niri-theme.kdl").read_text(encoding="utf-8")
        self.assertIn("gaps 4", niri_theme)
        self.assertIn("geometry-corner-radius 6", niri_theme)

        spacious = self.run_cli("config", "preset", "spacious")
        self.assertEqual(spacious.returncode, 0, spacious.stderr)
        cfg_spacious = json.loads(self.run_cli("config", "show").stdout)
        theme_spacious = json.loads(self.run_cli("theme", "show").stdout)
        self.assertEqual(cfg_spacious["bar"]["height"], 40)
        self.assertEqual(theme_spacious["metrics"]["gap"], 12)
        self.assertEqual(theme_spacious["metrics"]["radiusMd"], 4)
        self.assertEqual(theme_spacious["typography"]["sizeMd"], 15)

        balanced = self.run_cli("config", "preset", "balanced")
        self.assertEqual(balanced.returncode, 0, balanced.stderr)
        cfg_balanced = json.loads(self.run_cli("config", "show").stdout)
        theme_balanced = json.loads(self.run_cli("theme", "show").stdout)
        self.assertEqual(cfg_balanced["bar"]["height"], 30)
        self.assertEqual(theme_balanced["metrics"]["gap"], 8)
        self.assertEqual(theme_balanced["metrics"]["radiusMd"], 4)
        self.assertEqual(theme_balanced["typography"]["sizeMd"], 14)

        unknown = self.run_cli("config", "preset", "nonexistent")
        self.assertNotEqual(unknown.returncode, 0)
        self.assertIn("Unknown config preset", unknown.stderr)

    def test_apply_backups_stubs_and_theme_sync(self) -> None:
        existing_niri = self.xdg_config_home / "niri" / "config.kdl"
        existing_niri.parent.mkdir(parents=True, exist_ok=True)
        existing_niri.write_text("layout { gaps 2; }\n", encoding="utf-8")

        applied = self.run_cli("apply")
        self.assertEqual(applied.returncode, 0, applied.stderr)

        backup = existing_niri.with_name("config.kdl.bak")
        self.assertTrue(backup.is_file())
        self.assertEqual(backup.read_text(encoding="utf-8"), "layout { gaps 2; }\n")

        self.assertEqual(
            existing_niri.read_text(encoding="utf-8"),
            (REPO_ROOT / "desktop" / "niri" / "config.kdl").read_text(encoding="utf-8"),
        )
        self.assertTrue((self.xdg_config_home / "ghostty" / "config").is_file())
        self.assertTrue((self.xdg_config_home / "fish" / "config.fish").is_file())
        self.assertTrue((self.xdg_config_home / "micro" / "settings.json").is_file())
        self.assertTrue((self.xdg_config_home / "quickshell" / "veyra" / "shell.qml").is_file())

        for stub in ("niri.kdl", "ghostty.conf", "fish.fish"):
            self.assertTrue((self.user_veyra_dir / stub).is_file())
        for generated in ("ghostty-theme", "niri-theme.kdl", "fish-theme.fish"):
            self.assertTrue((self.user_veyra_dir / generated).is_file())
        self.assertTrue((self.user_veyra_dir / "agents" / "AGENTS.md").is_file())
        self.assertTrue((self.user_veyra_dir / "agents" / "skills" / "veyra" / "SKILL.md").is_file())
        self.assertTrue((self.xdg_config_home / "gtk-3.0" / "settings.ini").is_file())
        self.assertTrue((self.xdg_config_home / "gtk-4.0" / "settings.ini").is_file())

    def test_request_only_uses_registered_agent_and_preserves_arguments(self) -> None:
        from cli.system import cmd_request

        argv = [sys.executable, "one argument", "$(ignored)"]
        with patch("cli.system.os.execv") as execute, patch("cli.system.subprocess.run") as ipc, patch("sys.stderr"):
            self.assertEqual(cmd_request(["true"]), 2)
            self.assertEqual(cmd_request([]), 2)
            ipc.assert_not_called()
            for status in ("unavailable", "pending", ""):
                ipc.return_value = subprocess.CompletedProcess([], 0, status)
                self.assertEqual(cmd_request(argv), 1)
            ipc.side_effect = subprocess.TimeoutExpired("qs", 5)
            self.assertEqual(cmd_request(argv), 1)
            execute.assert_not_called()
            ipc.side_effect = None
            ipc.return_value = subprocess.CompletedProcess([], 0, "ready\n")
            cmd_request(argv)
            execute.assert_called_once_with("/usr/bin/pkexec", ["pkexec", "--disable-internal-agent", *argv])

    def test_doctor_reports_quickshell_qt_compatibility(self) -> None:
        qs = self.home_dir / ("qs.cmd" if os.name == "nt" else "qs")
        for output, expected in (
            ("Qt: 6.12.1 (built against 6.12.1)", "[ok]   Quickshell matches Qt 6.12.1"),
            ("Qt: 6.12.1 (built against 6.12.0)", "[warn] Quickshell built against Qt 6.12.0, running Qt 6.12.1"),
            ("unknown", "[warn] Could not determine"),
        ):
            with self.subTest(output=output):
                if os.name == "nt":
                    qs.write_text(f"@echo off\r\necho {output} 1>&2\r\n")
                else:
                    qs.write_text(f"#!/bin/sh\necho '{output}' >&2\n")
                    qs.chmod(0o755)
                result = self.run_cli("doctor", extra_env={"PATH": str(self.home_dir)})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(expected, result.stdout)

    def test_doctor_reports_health_and_detects_invalid_user_json(self) -> None:
        healthy = self.run_cli("doctor")
        self.assertEqual(healthy.returncode, 0, healthy.stderr)
        self.assertIn("Veyra Doctor", healthy.stdout)
        self.assertIn("[ok]", healthy.stdout)

        self.user_veyra_dir.mkdir(parents=True, exist_ok=True)
        (self.user_veyra_dir / "config.json").write_text("{broken json", encoding="utf-8")
        broken = self.run_cli("doctor")
        self.assertEqual(broken.returncode, 1)
        self.assertIn("[fail] config.json", broken.stdout)

    def test_snapshot_commands_dry_run(self) -> None:
        list_root = self.run_cli("snapshot", "list", "--dry-run")
        self.assertEqual(list_root.returncode, 0, list_root.stderr)
        self.assertEqual(list_root.stdout.strip(), "snapper -c root list")

        list_home_json = self.run_cli("snapshot", "list", "--config", "home", "--json", "--dry-run")
        self.assertEqual(list_home_json.returncode, 0, list_home_json.stderr)
        self.assertEqual(list_home_json.stdout.strip(), "snapper --jsonout -c home list")

        create_root = self.run_cli("snapshot", "create", "before-upgrade", "--dry-run")
        self.assertEqual(create_root.returncode, 0, create_root.stderr)
        self.assertIn("snapper -c root create --description before-upgrade", create_root.stdout)

        create_home = self.run_cli("snapshot", "create", "home-backup", "--config", "home", "--dry-run")
        self.assertEqual(create_home.returncode, 0, create_home.stderr)
        self.assertEqual(create_home.stdout.strip(), "snapper -c home create --description home-backup")

        rollback = self.run_cli("snapshot", "rollback", "42", "--dry-run")
        self.assertEqual(rollback.returncode, 0, rollback.stderr)
        self.assertEqual(rollback.stdout.strip(), "snapper rollback 42")

        bad_rollback = self.run_cli("snapshot", "rollback", "abc", "--dry-run")
        self.assertEqual(bad_rollback.returncode, 1)

        delete_root = self.run_cli("snapshot", "delete", "7", "--dry-run")
        self.assertEqual(delete_root.returncode, 0, delete_root.stderr)
        self.assertEqual(delete_root.stdout.strip(), "snapper -c root delete 7")

        delete_home = self.run_cli("snapshot", "delete", "9", "--config", "home", "--dry-run")
        self.assertEqual(delete_home.returncode, 0, delete_home.stderr)
        self.assertEqual(delete_home.stdout.strip(), "snapper -c home delete 9")

        bad_config = self.run_cli("snapshot", "list", "--config", "var", "--dry-run")
        self.assertEqual(bad_config.returncode, 1)

    def test_space_start_with_snapshot_dry_run(self) -> None:
        created = self.run_cli("space", "create", "agent-snap")
        self.assertEqual(created.returncode, 0, created.stderr)

        started = self.run_cli("space", "start", "agent-snap", "--snapshot", "--dry-run")
        self.assertEqual(started.returncode, 0, started.stderr)
        lines = [line for line in started.stdout.splitlines() if line.strip()]
        self.assertGreaterEqual(len(lines), 3)
        self.assertIn("snapper -c root create --description veyra-space:agent-snap", lines[0])
        self.assertTrue(any("wayvnc" in line for line in lines[1:]))

    def test_theme_sync_generates_gtk_settings_for_dark_and_light(self) -> None:
        dark_preset = self.run_cli("theme", "preset", "monochrome-dark")
        self.assertEqual(dark_preset.returncode, 0, dark_preset.stderr)
        dark_sync = self.run_cli("theme", "sync")
        self.assertEqual(dark_sync.returncode, 0, dark_sync.stderr)

        for gtk_ver in ("gtk-3.0", "gtk-4.0"):
            ini_path = self.xdg_config_home / gtk_ver / "settings.ini"
            self.assertTrue(ini_path.is_file())
            content = ini_path.read_text(encoding="utf-8")
            self.assertIn("[Settings]", content)
            self.assertIn("gtk-application-prefer-dark-theme=1", content)

        light_preset = self.run_cli("theme", "preset", "monochrome-light")
        self.assertEqual(light_preset.returncode, 0, light_preset.stderr)
        light_sync = self.run_cli("theme", "sync")
        self.assertEqual(light_sync.returncode, 0, light_sync.stderr)

        for gtk_ver in ("gtk-3.0", "gtk-4.0"):
            ini_path = self.xdg_config_home / gtk_ver / "settings.ini"
            content = ini_path.read_text(encoding="utf-8")
            self.assertIn("[Settings]", content)
            self.assertIn("gtk-application-prefer-dark-theme=0", content)

    def test_agents_sync_and_list_preserves_user_edits_and_custom_skills(self) -> None:
        existing_claude = self.home_dir / ".claude" / "CLAUDE.md"
        existing_claude.parent.mkdir(parents=True, exist_ok=True)
        existing_claude.write_text("old claude instructions\n", encoding="utf-8")

        dry = self.run_cli("agents", "sync", "--dry-run")
        self.assertEqual(dry.returncode, 0, dry.stderr)
        self.assertIn("[dry-run]", dry.stdout)
        self.assertFalse((self.user_veyra_dir / "agents" / "AGENTS.md").exists())

        synced = self.run_cli("agents", "sync")
        self.assertEqual(synced.returncode, 0, synced.stderr)

        backup = existing_claude.with_name("CLAUDE.md.bak")
        self.assertTrue(backup.is_file())
        self.assertEqual(backup.read_text(encoding="utf-8"), "old claude instructions\n")

        hub_dir = self.user_veyra_dir / "agents"
        hub_agents_md = hub_dir / "AGENTS.md"
        hub_veyra_skill = hub_dir / "skills" / "veyra" / "SKILL.md"
        self.assertTrue(hub_agents_md.is_file())
        self.assertTrue(hub_veyra_skill.is_file())

        expected_files = (
            self.home_dir / ".claude" / "CLAUDE.md",
            self.home_dir / ".codex" / "AGENTS.md",
            self.home_dir / ".agents" / "AGENTS.md",
        )
        expected_dirs = (
            self.home_dir / ".claude" / "skills",
            self.home_dir / ".codex" / "skills",
            self.home_dir / ".agents" / "skills",
        )
        for path in expected_files:
            self.assertTrue(path.is_file(), f"missing {path}")
        for path in expected_dirs:
            self.assertTrue(path.is_dir(), f"missing {path}")
            self.assertTrue((path / "veyra" / "SKILL.md").is_file())

        listed_text = self.run_cli("agents", "list")
        self.assertEqual(listed_text.returncode, 0, listed_text.stderr)
        self.assertIn("veyra", listed_text.stdout)

        listed_json = self.run_cli("agents", "list", "--json")
        self.assertEqual(listed_json.returncode, 0, listed_json.stderr)
        data = json.loads(listed_json.stdout)
        self.assertTrue(data["agents_md_exists"])
        skill_names = [s["name"] for s in data["skills"]]
        self.assertIn("veyra", skill_names)
        self.assertEqual(len(data["links"]), 6)
        for link in data["links"]:
            self.assertIn(link["status"], ("linked", "copied"))

        custom_agents_text = "# Custom Agent Rules\nKeep it minimal.\n"
        hub_agents_md.write_text(custom_agents_text, encoding="utf-8")
        custom_skill = hub_dir / "skills" / "custom-tool" / "SKILL.md"
        custom_skill.parent.mkdir(parents=True, exist_ok=True)
        custom_skill.write_text("---\nname: custom-tool\ndescription: User skill\n---\n", encoding="utf-8")

        resynced = self.run_cli("agents", "sync")
        self.assertEqual(resynced.returncode, 0, resynced.stderr)

        self.assertEqual(hub_agents_md.read_text(encoding="utf-8"), custom_agents_text)
        self.assertTrue(custom_skill.is_file())
        for path in expected_files:
            self.assertEqual(path.read_text(encoding="utf-8"), custom_agents_text)
        for path in expected_dirs:
            self.assertTrue((path / "custom-tool" / "SKILL.md").is_file())

        listed_after = json.loads(self.run_cli("agents", "list", "--json").stdout)
        skill_names_after = [s["name"] for s in listed_after["skills"]]
        self.assertIn("veyra", skill_names_after)
        self.assertIn("custom-tool", skill_names_after)

    def test_agents_sand_lifecycle_preservation_and_cli_detection(self) -> None:
        clean_path = {"PATH": "/usr/bin:/bin"}
        custom_veyra_dir = Path(self._tmp.name) / "custom-veyra"
        custom_env = {**clean_path, "VEYRA_CONFIG_DIR": str(custom_veyra_dir)}

        initial_json = self.run_cli("agents", "list", "--json", extra_env=custom_env)
        self.assertEqual(initial_json.returncode, 0, initial_json.stderr)
        initial_data = json.loads(initial_json.stdout)
        self.assertEqual(initial_data["sand"]["state"], "disabled")
        self.assertFalse(initial_data["sand"]["enabled"])
        self.assertFalse(initial_data["sand"]["installed"])
        self.assertIsNone(initial_data["sand"]["cli"])

        no_cli_status = self.run_cli("agents", "sand", "status", "--json", extra_env=clean_path)
        self.assertEqual(no_cli_status.returncode, 0, no_cli_status.stderr)
        no_cli_data = json.loads(no_cli_status.stdout)
        self.assertEqual(no_cli_data["state"], "disabled")
        self.assertFalse(no_cli_data["installed"])
        self.assertEqual(no_cli_data["runtime_status"], "unavailable")

        no_cli_open = self.run_cli("agents", "sand", "open", "--dry-run", extra_env=clean_path)
        self.assertNotEqual(no_cli_open.returncode, 0)
        self.assertIn("not found", no_cli_open.stderr)

        apps_without_sand = self.run_cli("apps", "list", extra_env=clean_path)
        self.assertEqual(apps_without_sand.returncode, 0, apps_without_sand.stderr)
        self.assertRegex(apps_without_sand.stdout, r"sand\s+ai\s+placeholder\s+placeholder")

        install_sand = self.run_cli("apps", "install", "sand", "--dry-run", extra_env=clean_path)
        self.assertNotEqual(install_sand.returncode, 0)
        self.assertIn("Sand", install_sand.stderr)

        dry_enable = self.run_cli("agents", "sand", "enable", "--dry-run", extra_env=custom_env)
        self.assertEqual(dry_enable.returncode, 0, dry_enable.stderr)
        self.assertIn("[dry-run]", dry_enable.stdout)
        self.assertFalse((self.home_dir / ".sand").exists())

        sync_first = self.run_cli("agents", "sync", extra_env=custom_env)
        self.assertEqual(sync_first.returncode, 0, sync_first.stderr)
        sync_second = self.run_cli("agents", "sync", extra_env=custom_env)
        self.assertEqual(sync_second.returncode, 0, sync_second.stderr)
        self.assertFalse((self.home_dir / ".sand").exists())

        enabled = self.run_cli("agents", "sand", "enable", extra_env=custom_env)
        self.assertEqual(enabled.returncode, 0, enabled.stderr)
        sand_root = self.home_dir / ".sand"
        sand_agents = sand_root / "agents"
        marker = sand_agents / "veyra"
        self.assertTrue(marker.is_file())
        self.assertFalse(marker.is_symlink())
        self.assertEqual(marker.read_text(encoding="utf-8"), "enabled\n")
        self.assertEqual(stat.S_IMODE(os.lstat(sand_root).st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(os.lstat(sand_agents).st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(os.lstat(marker).st_mode), 0o600)

        personal_agent = sand_agents / "AGENT.md"
        personal_agent.write_text("# Local Sand instructions\n", encoding="utf-8")
        personal_skill = sand_agents / "skill" / "personal" / "SKILL.md"
        personal_skill.parent.mkdir(parents=True, exist_ok=True)
        personal_skill.write_text("# Personal skill\n", encoding="utf-8")
        personal_cfg = sand_root / "config.json"
        personal_cfg.write_text('{"plugins":{"enabled":[]}}\n', encoding="utf-8")

        enabled_again = self.run_cli("agents", "sand", "enable", extra_env=custom_env)
        self.assertEqual(enabled_again.returncode, 0, enabled_again.stderr)
        self.assertEqual(marker.read_text(encoding="utf-8"), "enabled\n")

        applied = self.run_cli("apply", extra_env=custom_env)
        self.assertEqual(applied.returncode, 0, applied.stderr)
        resynced = self.run_cli("agents", "sync", extra_env=custom_env)
        self.assertEqual(resynced.returncode, 0, resynced.stderr)
        self.assertTrue(marker.is_file())
        self.assertEqual(marker.read_text(encoding="utf-8"), "enabled\n")
        for target in (
            self.home_dir / ".claude" / "CLAUDE.md",
            self.home_dir / ".codex" / "AGENTS.md",
            self.home_dir / ".agents" / "AGENTS.md",
        ):
            self.assertEqual(target.resolve(), (custom_veyra_dir / "agents" / "AGENTS.md").resolve())

        local_bin = self.home_dir / ".local" / "bin"
        local_bin.mkdir(parents=True, exist_ok=True)
        fake_sand = local_bin / "sand"
        fake_sand.write_text(
            "#!/bin/sh\n"
            "if [ \"$1\" = \"status\" ]; then echo 'Sand is running at http://127.0.0.1:5317'; exit 0; fi\n"
            "echo \"sand:$*\"\n",
            encoding="utf-8",
        )
        fake_sand.chmod(0o755)

        with_cli_list = self.run_cli("agents", "list", extra_env=custom_env)
        self.assertEqual(with_cli_list.returncode, 0, with_cli_list.stderr)
        self.assertIn("[enabled ]", with_cli_list.stdout)
        self.assertIn(str(fake_sand), with_cli_list.stdout)

        with_cli_status = self.run_cli("agents", "sand", "status", "--json", extra_env=custom_env)
        self.assertEqual(with_cli_status.returncode, 0, with_cli_status.stderr)
        status_data = json.loads(with_cli_status.stdout)
        self.assertEqual(status_data["state"], "enabled")
        self.assertTrue(status_data["installed"])
        self.assertEqual(status_data["cli"], str(fake_sand))
        self.assertTrue(status_data["running"])
        self.assertIn("http://127.0.0.1:5317", status_data["runtime_status"])

        open_dry = self.run_cli("agents", "sand", "open", "--dry-run", extra_env=custom_env)
        self.assertEqual(open_dry.returncode, 0, open_dry.stderr)
        self.assertEqual(open_dry.stdout.strip(), f"{fake_sand} open")

        serve_dry = self.run_cli("agents", "sand", "serve", "--dry-run", extra_env=custom_env)
        self.assertEqual(serve_dry.returncode, 0, serve_dry.stderr)
        self.assertEqual(serve_dry.stdout.strip(), f"{fake_sand} serve")

        apps_with_sand = self.run_cli("apps", "list", extra_env=clean_path)
        self.assertEqual(apps_with_sand.returncode, 0, apps_with_sand.stderr)
        self.assertRegex(apps_with_sand.stdout, r"sand\s+ai\s+placeholder\s+installed")

        dry_disable = self.run_cli("agents", "sand", "disable", "--dry-run", extra_env=custom_env)
        self.assertEqual(dry_disable.returncode, 0, dry_disable.stderr)
        self.assertIn("[dry-run]", dry_disable.stdout)
        self.assertTrue(marker.is_file())

        disabled = self.run_cli("agents", "sand", "disable", extra_env=custom_env)
        self.assertEqual(disabled.returncode, 0, disabled.stderr)
        self.assertFalse(marker.exists())
        self.assertEqual(personal_agent.read_text(encoding="utf-8"), "# Local Sand instructions\n")
        self.assertEqual(personal_skill.read_text(encoding="utf-8"), "# Personal skill\n")
        self.assertEqual(personal_cfg.read_text(encoding="utf-8"), '{"plugins":{"enabled":[]}}\n')

        disabled_again = self.run_cli("agents", "sand", "disable", extra_env=custom_env)
        self.assertEqual(disabled_again.returncode, 0, disabled_again.stderr)

    def test_agents_sand_rejects_symlinks_and_conflicts(self) -> None:
        clean_path = {"PATH": "/usr/bin:/bin"}
        sand_root = self.home_dir / ".sand"
        sand_agents = sand_root / "agents"
        marker = sand_agents / "veyra"

        sand_agents.mkdir(parents=True, exist_ok=True)
        marker.write_text("custom-user-value\n", encoding="utf-8")
        self.assertNotEqual(self.run_cli("agents", "sand", "enable", extra_env=clean_path).returncode, 0)
        self.assertNotEqual(self.run_cli("agents", "sand", "disable", extra_env=clean_path).returncode, 0)
        self.assertEqual(marker.read_text(encoding="utf-8"), "custom-user-value\n")
        listed = json.loads(self.run_cli("agents", "list", "--json", extra_env=clean_path).stdout)
        self.assertEqual(listed["sand"]["state"], "conflict")

        marker.unlink()
        marker.mkdir()
        self.assertNotEqual(self.run_cli("agents", "sand", "enable", extra_env=clean_path).returncode, 0)
        self.assertNotEqual(self.run_cli("agents", "sand", "disable", extra_env=clean_path).returncode, 0)
        self.assertTrue(marker.is_dir())
        marker.rmdir()

        target = self.home_dir / "elsewhere"
        target.write_text("enabled\n", encoding="utf-8")
        marker.symlink_to(target)
        self.assertNotEqual(self.run_cli("agents", "sand", "enable", extra_env=clean_path).returncode, 0)
        self.assertNotEqual(self.run_cli("agents", "sand", "disable", extra_env=clean_path).returncode, 0)
        self.assertTrue(marker.is_symlink())
        marker.unlink()

        real_agents_dir = self.home_dir / "real-agents"
        real_agents_dir.mkdir()
        sand_agents.rmdir()
        sand_agents.symlink_to(real_agents_dir, target_is_directory=True)
        self.assertNotEqual(self.run_cli("agents", "sand", "enable", extra_env=clean_path).returncode, 0)
        self.assertNotEqual(self.run_cli("agents", "sand", "disable", extra_env=clean_path).returncode, 0)
        listed_dir_link = json.loads(self.run_cli("agents", "list", "--json", extra_env=clean_path).stdout)
        self.assertEqual(listed_dir_link["sand"]["state"], "conflict")
        sand_agents.unlink()

        real_sand_dir = self.home_dir / "real-sand"
        real_sand_dir.mkdir()
        sand_root.rmdir()
        sand_root.symlink_to(real_sand_dir, target_is_directory=True)
        self.assertNotEqual(self.run_cli("agents", "sand", "enable", extra_env=clean_path).returncode, 0)
        self.assertNotEqual(self.run_cli("agents", "sand", "disable", extra_env=clean_path).returncode, 0)

    def test_agents_sand_real_plugin_integration(self) -> None:
        sand_repo = REPO_ROOT.parent / "sand"
        agents_plugin = sand_repo / "server" / "plugins" / "agents.mjs"
        node_bin = shutil.which("node")
        if not agents_plugin.is_file() or not node_bin:
            self.skipTest("Local Sand checkout or node binary unavailable")

        custom_veyra_dir = Path(self._tmp.name) / "custom-veyra"
        env = {
            "PATH": "/usr/bin:/bin",
            "VEYRA_CONFIG_DIR": str(custom_veyra_dir),
        }
        self.assertEqual(self.run_cli("agents", "sync", extra_env=env).returncode, 0)
        second_skill = custom_veyra_dir / "agents" / "skills" / "second-skill" / "SKILL.md"
        second_skill.parent.mkdir(parents=True, exist_ok=True)
        second_skill.write_text("# Second Veyra Skill\n", encoding="utf-8")

        probe_script = (
            "import 'tsx/esm';\n"
            "const { createApp } = await import('drydock/browser');\n"
            f"const {{ agents, agentsPlugin }} = await import({json.dumps(agents_plugin.as_uri())});\n"
            "const app = createApp();\n"
            f"app.plugin(agentsPlugin({json.dumps(str(self.home_dir / '.sand'))}, process.env));\n"
            "await app.settled();\n"
            "const result = await app.get(agents).discover();\n"
            "await app.dispose();\n"
            "console.log(JSON.stringify(result));\n"
        )

        def discover() -> dict[str, object]:
            node_env = os.environ.copy()
            node_env["HOME"] = str(self.home_dir)
            node_env["XDG_CONFIG_HOME"] = str(self.xdg_config_home)
            node_env["VEYRA_CONFIG_DIR"] = str(custom_veyra_dir)
            proc = subprocess.run(
                [node_bin, "--input-type=module", "-e", probe_script],
                cwd=sand_repo,
                capture_output=True,
                text=True,
                env=node_env,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            return json.loads(proc.stdout)

        before = discover()
        self.assertIsNone(before["instructions"])
        self.assertEqual(before["skills"], [])

        self.assertEqual(self.run_cli("agents", "sand", "enable", extra_env=env).returncode, 0)
        after_enable = discover()
        self.assertEqual(
            after_enable["instructions"]["path"],
            str(custom_veyra_dir / "agents" / "AGENTS.md"),
        )
        enabled_skills = {item["name"]: item for item in after_enable["skills"]}
        self.assertEqual(set(enabled_skills), {"veyra", "second-skill"})

        local_agent = self.home_dir / ".sand" / "agents" / "AGENT.md"
        local_agent.write_text("# Local Sand Override\n", encoding="utf-8")
        local_veyra = self.home_dir / ".sand" / "agents" / "skill" / "veyra" / "SKILL.md"
        local_veyra.parent.mkdir(parents=True, exist_ok=True)
        local_veyra.write_text("# Local Veyra Skill Override\n", encoding="utf-8")

        with_override = discover()
        self.assertEqual(with_override["instructions"]["path"], str(local_agent))
        self.assertEqual(with_override["instructions"]["markdown"], "# Local Sand Override\n")
        override_skills = {item["name"]: item for item in with_override["skills"]}
        self.assertEqual(set(override_skills), {"veyra", "second-skill"})
        self.assertEqual(override_skills["veyra"]["path"], str(local_veyra))
        self.assertEqual(override_skills["second-skill"]["path"], str(second_skill))

        self.assertEqual(self.run_cli("agents", "sand", "disable", extra_env=env).returncode, 0)
        after_disable = discover()
        self.assertEqual(after_disable["instructions"]["path"], str(local_agent))
        disabled_skills = {item["name"]: item for item in after_disable["skills"]}
        self.assertEqual(set(disabled_skills), {"veyra"})
        self.assertEqual(disabled_skills["veyra"]["path"], str(local_veyra))


if __name__ == "__main__":
    unittest.main()
