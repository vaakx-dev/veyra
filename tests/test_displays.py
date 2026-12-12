import io
import tempfile
import unittest
from pathlib import Path
from unittest.mock import call, patch

from shell.services import displays


class DisplayTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / "niri-display-settings.kdl"
        self.path.write_text('output "DP-2" { scale 1; }\n')
        self.before = self.path.read_text()

    def preview(self, reply):
        data = [{"name": "eDP-1", "scale": "100", "mode": "1920x1080@60",
                 "modes": ["1920x1080@60"], "transform": "normal"}]
        with (patch.object(displays, "snapshot", return_value=data),
              patch.object(displays, "niri") as niri,
              patch.object(displays.select, "select", return_value=([1] if reply else [], [], [])),
              patch.object(displays.sys, "stdin", io.StringIO(reply)),
              patch.object(displays.sys, "stdout", io.StringIO())):
            displays.preview(self.path, "eDP-1", "125", "1920x1080@60", "normal")
            return niri.call_args_list

    def test_timeout_or_cancel_reverts_unsaved_scale(self):
        for action in ("", "revert\n"):
            self.assertEqual(self.preview(action), [call("output", "eDP-1", "scale", "1.25"),
                                                    call("output", "eDP-1", "scale", "1")])
            self.assertEqual(self.before, self.path.read_text())

    @patch.object(displays.subprocess, "run")
    def test_keep_preserves_other_displays(self, validate):
        self.assertEqual(self.preview("keep\n"), [call("output", "eDP-1", "scale", "1.25")])
        validate.assert_called_once()
        self.assertIn(self.before, self.path.read_text())
        self.assertIn('output "eDP-1" { scale 1.25;', self.path.read_text())
