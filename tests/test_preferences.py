import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from cli import desktop, paths, preferences, session


class PreferencesTests(unittest.TestCase):
    def test_only_supported_battery_thresholds(self):
        with tempfile.TemporaryDirectory() as root:
            folder = Path(root)
            for name, start, end in (("BAT0", 60, 85), ("BAT1", 98, 80), ("AC", 0, 100)):
                battery = folder / name
                battery.mkdir()
                (battery / "charge_control_start_threshold").write_text(str(start))
                (battery / "charge_control_end_threshold").write_text(str(end))
            self.assertEqual(preferences.thresholds(folder), {"BAT0": {"limit": 85, "minimum": 61}})
        with patch.object(preferences, "thresholds", return_value={}):
            with self.assertRaises(ValueError):
                preferences.charge_limit("BAT0", "80")

    def test_shortcut_changes_only_the_binding(self):
        self.assertEqual(desktop.render_shortcuts({}), desktop.TEMPLATE.read_text())
        changed = desktop.render_shortcuts({"Mod+Return": "Mod+Alt+Y"})
        self.assertIn('Mod+Alt+Y { spawn "ghostty"; }', changed)
        for invalid in ("Mod+Space", "Mod+P { quit; }"):
            with self.assertRaises(ValueError):
                desktop.render_shortcuts({"Mod+Return": invalid})

    def test_desktop_limits(self):
        self.assertEqual(desktop.layout({}).count("workspace "), 4)
        self.assertEqual(desktop.layout({"desktop": {"workspaces": 7}}).count("workspace "), 7)
        self.assertEqual(desktop.layout({"desktop": {"workspaces": 100}}).count("workspace "), 4)
        self.assertIn("xcursor-size 40", desktop.layout({"accessibility": {"cursor": True}}))

    def test_input_renderer_keeps_keyboard_and_mouse_options_independent(self):
        config = {"input": {"layout": "gb", "leftHanded": True, "acceleration": False}}
        rendered = desktop.render_input(config)
        self.assertIn('layout "gb"', rendered)
        self.assertIn("left-handed", rendered)
        self.assertIn('accel-profile "flat"', rendered)
        self.assertNotIn("left-handed", desktop.render_input({}))

    def test_optional_watchers(self):
        commands = session.session_commands({"clipboard": {"remember": False}, "power": {"lid": "Lock"}})
        self.assertIsNone(commands["clipboard"])
        self.assertEqual(commands["lid"][-1], "Lock")
        self.assertIsNone(session.session_commands({})["lid"])

    def test_lock_is_always_configured(self):
        default = session.idle_command({})
        self.assertIn("300", default)
        self.assertNotIn("systemctl suspend", " ".join(default))
        self.assertIn("before-sleep", default)
        self.assertIn("300", session.idle_command({"lock": 0}))
        self.assertIn("120", session.idle_command({"lock": 2}))

    @patch.object(preferences, "profiles", return_value=[dict(uuid="a", device="en0", kind="802-3-ethernet")])
    @patch.object(preferences, "run")
    def test_network_validation(self, run, _):
        for key, value in [("ip", "192.168.1.0"), ("dns", "a.example"), ("auto", "off;")]:
            with self.assertRaises(ValueError):
                preferences.change_network("a", key, value)
        run.assert_not_called()
        preferences.change_network("a", "dns", "")
        self.assertEqual(run.call_args.args[-2:], ("ipv4.ignore-auto-dns", "no"))

    @patch.object(session, "run")
    def test_snapshot_pruning_excludes_manual_snapshots(self, run):
        rows = [dict(number=i, description=session.AUTO) for i in range(2, 8)]
        rows.append(dict(number=1, description="manual"))
        run.return_value = json.dumps({"home": rows})
        session.prune_snapshots("home", 5)
        self.assertEqual([c.args[-1] for c in run.call_args_list if "delete" in c.args], ["2"])

    @patch.object(session, "snapshot")
    @patch.object(session, "run")
    def test_maintenance_defaults_and_schedule(self, run, snapshot):
        run.return_value = '{"home": []}'
        state = {}
        session.housekeeping({}, state, 1000000)
        run.assert_not_called()
        snapshot.assert_not_called()
        settings = {"maintenance": {"home": "Daily"}}
        for now in (1000000, 1000030):
            session.housekeeping(settings, state, now)
        snapshot.assert_called_once_with("home")

    def test_session_reconfigures_and_stops_watchers(self):
        import os

        with tempfile.TemporaryDirectory() as d:
            root = Path(d)

            def update(_):
                (root / "config.json").write_text(
                    json.dumps({"power": {"lock": 15}, "clipboard": {"limit": 100}})
                )

            with (
                patch.dict(
                    os.environ,
                    {
                        "XDG_RUNTIME_DIR": d,
                        "XDG_STATE_HOME": d,
                        "WAYLAND_DISPLAY": "fake",
                        "NIRI_SOCKET": "",
                        "VEYRA_CONFIG_DIR": d,
                    },
                ),
                patch.object(Path, "is_socket", side_effect=[True, True, False]),
                patch.object(session.shutil, "which", return_value=True),
                patch.object(session.subprocess, "Popen") as start,
                patch.object(session.time, "sleep", side_effect=update),
            ):
                session.supervise()
            commands = [call.args[0] for call in start.call_args_list]
            self.assertIn("300", commands[0])
            self.assertIn("750", commands[1])
            self.assertIn("900", commands[2])
            self.assertIn("100", commands[3])

    def test_network_preserves_empty_and_trailing_fields(self):
        profile = {"uuid": "u-1", "device": "en0", "kind": "802-3-ethernet", "name": "Wired"}
        raw_output = "\nunknown\n\nno\nauto\n\n\n"
        completed = subprocess.CompletedProcess([], 0, stdout=raw_output)
        with (
            patch.object(preferences, "profiles", return_value=[profile]),
            patch("cli.process.subprocess.run", return_value=completed),
        ):
            details = preferences.network("u-1")
        self.assertEqual(
            details,
            {
                "uuid": "u-1",
                "auto": "",
                "metered": "unknown",
                "dns": "",
                "ignoreDns": "no",
                "method": "auto",
                "address": "",
                "gateway": "",
            },
        )

    def test_desktop_rejects_bool_for_workspaces(self):
        self.assertEqual(desktop.layout({"desktop": {"workspaces": True}}).count("workspace "), 4)
        self.assertEqual(desktop.layout({"desktop": {"workspaces": False}}).count("workspace "), 4)

    @patch.object(preferences, "profiles", return_value=[dict(uuid="a", device="en0", kind="802-3-ethernet")])
    def test_validation_returns_clean_error_messages(self, _):
        with self.assertRaisesRegex(ValueError, "comma-separated IPv4 DNS"):
            preferences.change_network("a", "dns", "not-an-ip")
        with self.assertRaisesRegex(ValueError, "valid IPv4 address with prefix"):
            preferences.change_network("a", "ip", "bad/24")
        with self.assertRaisesRegex(ValueError, "valid IPv4 gateway"):
            preferences.change_network("a", "ip", "192.168.1.2/24,bad")
        with self.assertRaisesRegex(ValueError, "Enter a valid port"):
            preferences.system_change("proxyPort", "not-a-port")

    def test_supervise_uses_resolved_config_defaults(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            defaults_dir = root / "defaults"
            user_dir = root / "user"
            defaults_dir.mkdir()
            user_dir.mkdir()
            (defaults_dir / "config.json").write_text(
                json.dumps({"power": {"lock": 10}, "clipboard": {"limit": 250}})
            )
            with (
                patch.object(paths, "DEFAULT_CONFIG_DIR", defaults_dir),
                patch.dict(
                    os.environ,
                    {
                        "XDG_RUNTIME_DIR": d,
                        "XDG_STATE_HOME": d,
                        "WAYLAND_DISPLAY": "fake",
                        "NIRI_SOCKET": "",
                        "VEYRA_CONFIG_DIR": str(user_dir),
                    },
                ),
                patch.object(Path, "is_socket", side_effect=[True, False]),
                patch.object(session.shutil, "which", return_value=True),
                patch.object(session.subprocess, "Popen") as start,
                patch.object(session.time, "sleep"),
            ):
                session.supervise()
            commands = [call.args[0] for call in start.call_args_list]
            self.assertIn("600", commands[0])
            self.assertIn("250", commands[1])

    @patch.object(session, "prune_snapshots")
    @patch.object(session, "notify")
    @patch.object(session, "snapshot", side_effect=[OSError("busy"), None])
    def test_housekeeping_retries_failed_job_instead_of_stamping_period(self, snapshot, _, prune):
        state = {}
        settings = {"maintenance": {"home": "Daily"}}
        session.housekeeping(settings, state, 1000000)
        self.assertNotIn("home", state)
        self.assertTrue(state.get("home snapshotError"))
        session.housekeeping(settings, state, 1000030)
        self.assertEqual(snapshot.call_count, 2)
        prune.assert_called_once_with("home", 10)
        self.assertEqual(state.get("home"), 1000030)
        self.assertNotIn("home snapshotError", state)

    def test_lid_monitor_exits_cleanly_when_no_lid_device_exists(self):
        with (
            patch.dict(os.environ, {"WAYLAND_DISPLAY": "fake", "VEYRA_SPACE": ""}),
            patch.object(Path, "glob", return_value=iter(())),
        ):
            self.assertEqual(session.cmd_session(["lid", "Lock"]), 0)

    @patch.object(session, "notify")
    @patch.object(session, "run")
    def test_cleanup_failure_retries_only_pruning(self, run, notify):
        run.side_effect = ["", OSError("list failed"), OSError("still busy"), '{"home": []}']
        settings = {"maintenance": {"home": "Daily"}}
        state = {}
        for elapsed in (0, 30, 60, 300, 600, 630):
            session.housekeeping(settings, state, 1000000 + elapsed)
        self.assertEqual(state, {"home": 1000000})
        self.assertEqual(sum("create" in call.args for call in run.call_args_list), 1)
        self.assertEqual(sum("list" in call.args for call in run.call_args_list), 3)
        notify.assert_called_once()

    def test_lid_never_suspends_after_lock_error(self):
        for error in (OSError(), subprocess.TimeoutExpired("qs", 6), subprocess.CalledProcessError(1, "qs")):
            with self.subTest(error=error), patch.object(session, "run", side_effect=error) as run:
                session.handle_lid_close("Suspend")
                run.assert_called_once_with("qs", "-c", "veyra", "ipc", "call", "lock", "lock")

    @patch.object(session.time, "sleep")
    def test_lid_waits_for_compositor_confirmation(self, sleep):
        with patch.object(session, "run", return_value="unsecured") as run:
            session.handle_lid_close("Suspend")
            self.assertFalse(any("suspend" in call.args for call in run.call_args_list))
        with patch.object(session, "run", side_effect=["", "unsecured", "secure", ""]) as run:
            session.handle_lid_close("Suspend")
            self.assertEqual([call.args[-1] for call in run.call_args_list], ["lock", "status", "status", "suspend"])
