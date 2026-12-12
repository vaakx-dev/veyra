import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from shell.services.defaults import choices


class DefaultAppTests(unittest.TestCase):
    def test_hidden_alias_resolves_to_visible_name_and_selection(self):
        with tempfile.TemporaryDirectory() as root, patch.dict(os.environ, {"XDG_DATA_HOME": root}):
            apps = Path(root) / "applications"
            apps.mkdir()
            entry = "[Desktop Entry]\nName=Example Browser\nExec=example %U\n"
            (apps / "legacy.desktop").write_text(entry + "NoDisplay=true\n")
            (apps / "example.desktop").write_text(entry + "[Desktop Action New]\nName=New Window\n")
            for order in (["legacy.desktop", "example.desktop"], ["example.desktop", "legacy.desktop"]):
                for active in order:
                    self.assertEqual(
                        choices(order, active), ({"Example Browser": "example.desktop"}, "Example Browser")
                    )

    def test_distinct_commands_with_same_name_are_selectable(self):
        with patch("shell.services.defaults.desktop_info", side_effect=lambda app: ("Editor", app, False)):
            apps, current = choices(["one.desktop", "two.desktop"], "two.desktop")
            self.assertEqual(len(apps), 2)
            self.assertEqual(apps[current], "two.desktop")
