from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

REPO_ROOT = Path(__file__).resolve().parent.parent
CLI_PATH = REPO_ROOT / "cli" / "veyra"

if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from spaces import bridge, manager


class SpacesManagerAndBridgeTestCase(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.spaces_dir = self.root / "spaces"
        self.runtime_dir = self.root / "runtime"
        self.prev_env = {
            "VEYRA_SPACES_DIR": os.environ.get("VEYRA_SPACES_DIR"),
            "XDG_RUNTIME_DIR": os.environ.get("XDG_RUNTIME_DIR"),
        }
        os.environ["VEYRA_SPACES_DIR"] = str(self.spaces_dir)
        os.environ["XDG_RUNTIME_DIR"] = str(self.runtime_dir)
        self.addCleanup(self.restore_env)

    def restore_env(self) -> None:
        for key, value in self.prev_env.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value

    def run_cli(self, *args: str) -> subprocess.CompletedProcess[str]:
        env = dict(os.environ)
        env["VEYRA_SPACES_DIR"] = str(self.spaces_dir)
        env["XDG_RUNTIME_DIR"] = str(self.runtime_dir)
        return subprocess.run(
            [sys.executable, str(CLI_PATH), *args],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )

    def test_create_list_duplicate_invalid_stop_destroy(self) -> None:
        for bad_name in ("", "Upper", "-dash", "has space", "a" * 33, "bad/slash"):
            with self.assertRaises(manager.SpaceValidationError):
                manager.create_space(bad_name)

        with self.assertRaises(manager.SpaceValidationError):
            manager.create_space("bad-res", width=100, height=1080)

        created = manager.create_space("agent-1", width=1600, height=900)
        space = created["space"]
        self.assertEqual(space["name"], "agent-1")
        self.assertEqual(space["wayland_display"], "veyra-space-agent-1")
        self.assertEqual(space["width"], 1600)
        self.assertEqual(space["height"], 900)
        self.assertEqual(space["status"], "stopped")
        self.assertTrue(Path(created["state_path"]).is_file())
        self.assertTrue(Path(space["clipboard_file"]).is_file())

        with self.assertRaises(manager.SpaceExistsError):
            manager.create_space("agent-1")

        listed = manager.list_spaces()
        self.assertEqual(len(listed), 1)
        self.assertEqual(listed[0]["name"], "agent-1")

        stopped = manager.stop_space("agent-1")
        self.assertEqual(stopped["space"]["status"], "stopped")

        destroyed = manager.destroy_space("agent-1")
        self.assertTrue(destroyed["destroyed"])
        self.assertEqual(manager.list_spaces(), [])

    def test_stale_pid_reconciles_to_stopped(self) -> None:
        created = manager.create_space("stale-box")
        state_path = Path(created["state_path"])
        data = json.loads(state_path.read_text(encoding="utf-8"))
        data["status"] = "running"
        data["pid"] = 99999999
        state_path.write_text(json.dumps(data), encoding="utf-8")

        loaded = manager.get_space("stale-box")
        self.assertEqual(loaded["status"], "stopped")
        self.assertIsNone(loaded["pid"])

    def test_build_space_env_isolation(self) -> None:
        created = manager.create_space("env-box")
        space = created["space"]
        env = bridge.build_space_env(
            space,
            base_env={
                "PATH": "/usr/bin",
                "DISPLAY": ":0",
                "NIRI_SOCKET": "/run/user/1000/niri.sock",
                "WAYLAND_DISPLAY": "wayland-1",
            },
        )
        self.assertEqual(env["WAYLAND_DISPLAY"], "veyra-space-env-box")
        self.assertEqual(env["GDK_BACKEND"], "wayland")
        self.assertEqual(env["QT_QPA_PLATFORM"], "wayland")
        self.assertEqual(env["SDL_VIDEODRIVER"], "wayland")
        self.assertEqual(env["MOZ_ENABLE_WAYLAND"], "1")
        self.assertEqual(env["XDG_SESSION_DESKTOP"], "veyra-space")
        self.assertEqual(env["VEYRA_SPACE"], "env-box")
        self.assertNotIn("DISPLAY", env)
        self.assertNotIn("NIRI_SOCKET", env)

    def test_private_runtime_for_clients(self):
        space = manager.create_space("private")["space"]
        space["sway_socket"] = str(Path(space["runtime_dir"])/"sway.sock")
        space["wayland_display"] = str(Path(space["runtime_dir"])/"wayland-3")
        env = bridge.build_space_env(space, {"SWAYSOCK":"other","WAYLAND_SOCKET":"3",
             "XDG_RUNTIME_DIR":"/shared","DBUS_SESSION_BUS_ADDRESS":"host"})
        self.assertEqual(env["XDG_RUNTIME_DIR"],space["runtime_dir"])
        self.assertEqual(env["SWAYSOCK"],space["sway_socket"])
        self.assertEqual(env["WAYLAND_DISPLAY"],space["wayland_display"])
        self.assertNotIn("WAYLAND_SOCKET",env)
        self.assertNotIn("DBUS_SESSION_BUS_ADDRESS",env)

    def test_failed_state_write_stops_both_children(self):
        manager.create_space("rollback")
        sway, viewer = Mock(pid=101), Mock(pid=102)
        for child in (sway,viewer):
            child.poll.return_value = None
        with (
            patch.object(manager.shutil, "which", return_value=True),
            patch.object(manager,"launch",side_effect=[sway,viewer]),
            patch.object(manager,"connect_sway"),
            patch.object(manager,"wait_socket"),
            patch.object(manager,"atomic_write_json",side_effect=OSError("full")),
            self.assertRaises(OSError),
        ):
            manager.start_space("rollback")
        for child in (viewer,sway):
            child.terminate.assert_called_once()
            child.wait.assert_called_once()
        self.assertEqual(manager.get_space("rollback")["status"],"stopped")

    def test_dry_run_plans_manager_and_bridge(self) -> None:
        manager.create_space("plan-box")

        start_plan = manager.start_space("plan-box", dry_run=True)
        self.assertTrue(start_plan["dry_run"])
        self.assertEqual(start_plan["compositor"]["env"]["WLR_BACKENDS"], "headless")
        self.assertEqual(start_plan["compositor"]["env"]["WLR_LIBINPUT_NO_DEVICES"], "1")
        self.assertEqual(start_plan["compositor"]["env"]["WAYLAND_DISPLAY"], "veyra-space-plan-box")
        self.assertEqual(start_plan["wayvnc"]["command"][0], "wayvnc")
        self.assertIn("--unix-socket", start_plan["wayvnc"]["command"])

        attach_plan = bridge.attach_space("plan-box", fullscreen=True, dry_run=True)
        self.assertTrue(attach_plan["dry_run"])
        self.assertEqual(attach_plan["viewer"], "vncviewer")
        self.assertEqual(attach_plan["command"][-1],start_plan["wayvnc"]["command"][-1])
        self.assertIn("-AcceptClipboard=0",attach_plan["command"])
        self.assertIn("-SendClipboard=0",attach_plan["command"])
        self.assertEqual(start_plan["compositor"]["compositor"],"sway")
        self.assertTrue(attach_plan["fullscreen"])

        exec_plan = bridge.exec_in_space("plan-box", ["ghostty", "-e", "fish"], dry_run=True)
        self.assertEqual(exec_plan["command"], ["ghostty", "-e", "fish"])
        self.assertEqual(exec_plan["env"]["WAYLAND_DISPLAY"], "veyra-space-plan-box")

        shot_target = str(self.root / "out.png")
        shot_plan = bridge.screenshot_space("plan-box", shot_target, dry_run=True)
        self.assertEqual(shot_plan["command"], ["grim", shot_target])
        self.assertEqual(shot_plan["env"]["WAYLAND_DISPLAY"], "veyra-space-plan-box")

        type_plan = bridge.input_space("plan-box", "type", ["hello", "world"], dry_run=True)
        self.assertEqual(type_plan["action"], "type")
        self.assertIn("hello world", type_plan["command"])

        key_plan = bridge.input_space("plan-box", "key", ["ctrl", "Return"], dry_run=True)
        self.assertEqual(key_plan["action"], "key")
        self.assertEqual(key_plan["env"]["WAYLAND_DISPLAY"], "veyra-space-plan-box")

        move_plan = bridge.input_space("plan-box", "move", ["320", "240"], dry_run=True)
        self.assertEqual(move_plan["action"], "move")
        self.assertEqual(move_plan["tool"],"swaymsg")
        self.assertIn("320", move_plan["command"])
        self.assertIn("240", move_plan["command"])

        click_plan = bridge.input_space("plan-box", "click", ["right"], dry_run=True)
        self.assertEqual(click_plan["action"], "click")

        clip_get = bridge.clipboard_space("plan-box", "get", dry_run=True)
        self.assertEqual(clip_get["command"], ["wl-paste", "--no-newline"])
        self.assertEqual(clip_get["env"]["WAYLAND_DISPLAY"], "veyra-space-plan-box")

        clip_set = bridge.clipboard_space("plan-box", "set", text="copied", dry_run=True)
        self.assertEqual(clip_set["command"], ["wl-copy"])
        self.assertEqual(clip_set["text"], "copied")

    def test_cli_space_end_to_end(self) -> None:
        create_res = self.run_cli("space", "create", "dev_1", "--width", "1280", "--height", "720")
        self.assertEqual(create_res.returncode, 0, create_res.stderr)
        self.assertIn("veyra-space-dev_1", create_res.stdout)

        dup_res = self.run_cli("space", "create", "dev_1")
        self.assertNotEqual(dup_res.returncode, 0)

        bad_res = self.run_cli("space", "create", "INVALID")
        self.assertNotEqual(bad_res.returncode, 0)

        list_res = self.run_cli("space", "list", "--json")
        self.assertEqual(list_res.returncode, 0, list_res.stderr)
        listed = json.loads(list_res.stdout)
        self.assertEqual(len(listed), 1)
        self.assertEqual(listed[0]["name"], "dev_1")
        self.assertEqual(listed[0]["wayland_display"], "veyra-space-dev_1")
        self.assertEqual(listed[0]["width"], 1280)
        self.assertEqual(listed[0]["height"], 720)

        start_res = self.run_cli("space", "start", "dev_1", "--dry-run")
        self.assertEqual(start_res.returncode, 0, start_res.stderr)
        self.assertIn("WLR_BACKENDS=headless", start_res.stdout)
        self.assertIn("WAYLAND_DISPLAY=veyra-space-dev_1", start_res.stdout)
        self.assertIn("wayvnc", start_res.stdout)

        attach_res = self.run_cli("space", "attach", "dev_1", "--fullscreen", "--dry-run")
        self.assertEqual(attach_res.returncode, 0, attach_res.stderr)
        self.assertTrue(
            "wlvncc" in attach_res.stdout or "vncviewer" in attach_res.stdout,
            attach_res.stdout,
        )

        exec_res = self.run_cli("space", "exec", "dev_1", "--", "ghostty", "-e", "fish", "--dry-run")
        self.assertEqual(exec_res.returncode, 0, exec_res.stderr)
        self.assertIn("WAYLAND_DISPLAY=veyra-space-dev_1", exec_res.stdout)
        self.assertIn("ghostty -e fish", exec_res.stdout)

        shot_res = self.run_cli("space", "screenshot", "dev_1", "capture.png", "--dry-run")
        self.assertEqual(shot_res.returncode, 0, shot_res.stderr)
        self.assertIn("grim capture.png", shot_res.stdout)

        for input_args in (
            ("type", "hello"),
            ("key", "Return"),
            ("move", "100", "200"),
            ("click", "left"),
        ):
            in_res = self.run_cli("space", "input", "dev_1", *input_args, "--dry-run")
            self.assertEqual(in_res.returncode, 0, in_res.stderr)
            self.assertIn("WAYLAND_DISPLAY=veyra-space-dev_1", in_res.stdout)

        clip_get_res = self.run_cli("space", "clipboard", "dev_1", "get", "--dry-run")
        self.assertEqual(clip_get_res.returncode, 0, clip_get_res.stderr)
        self.assertIn("wl-paste", clip_get_res.stdout)

        clip_set_res = self.run_cli("space", "clipboard", "dev_1", "set", "hello", "--dry-run")
        self.assertEqual(clip_set_res.returncode, 0, clip_set_res.stderr)
        self.assertIn("wl-copy", clip_set_res.stdout)

        stop_res = self.run_cli("space", "stop", "dev_1")
        self.assertEqual(stop_res.returncode, 0, stop_res.stderr)

        destroy_res = self.run_cli("space", "destroy", "dev_1")
        self.assertEqual(destroy_res.returncode, 0, destroy_res.stderr)

        after_list = json.loads(self.run_cli("space", "list", "--json").stdout)
        self.assertEqual(after_list, [])


if __name__ == "__main__":
    unittest.main()
