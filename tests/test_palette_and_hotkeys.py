from __future__ import annotations

import re
import unittest
from pathlib import Path

from cli.config import CONFIG_PRESETS
from cli.theme_presets import THEME_PRESETS

REPO_ROOT = Path(__file__).resolve().parent.parent
NIRI_CONFIG_PATH = REPO_ROOT / "desktop" / "niri" / "shortcuts.kdl"
SHELL_QML_PATH = REPO_ROOT / "shell" / "shell.qml"
PALETTE_QML_PATH = REPO_ROOT / "shell" / "components" / "CommandPalette.qml"
KEYBINDINGS_QML_PATH = REPO_ROOT / "shell" / "components" / "KeybindingsOverlay.qml"


def _parse_niri_binds(source: str) -> list[tuple[str, str]]:
    match = re.search(r"binds\s*\{(?P<body>.*?)\n\}", source, re.DOTALL)
    if match is None:
        raise AssertionError("binds {} block not found in desktop/niri/shortcuts.kdl")
    body = match.group("body")
    binds: list[tuple[str, str]] = []
    for raw_line in body.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        bind_match = re.match(r"^([A-Za-z0-9_+]+)(?:\s+[^{]+)?\s*\{(.*)\}$", line)
        if bind_match is None:
            raise AssertionError(f"Unrecognized bind line: {line}")
        binds.append((bind_match.group(1), bind_match.group(2).strip()))
    return binds


class TestNiriHotkeys(unittest.TestCase):
    def setUp(self) -> None:
        self.source = NIRI_CONFIG_PATH.read_text(encoding="utf-8")
        self.binds = _parse_niri_binds(self.source)
        self.bind_map = dict(self.binds)

    def test_no_duplicate_keybinds(self) -> None:
        keys = [key for key, _ in self.binds]
        seen: set[str] = set()
        duplicates: list[str] = []
        for key in keys:
            if key in seen:
                duplicates.append(key)
            seen.add(key)
        self.assertEqual(duplicates, [], f"Duplicate binds found: {duplicates}")

    def test_omarchy_core_and_overlay_binds(self) -> None:
        for removed_key in (
            "Mod+Q",
            "Mod+Shift+F",
            "Mod+H",
            "Mod+J",
            "Mod+L",
            "Mod+Shift+H",
            "Mod+Shift+J",
            "Mod+Shift+K",
            "Mod+Shift+L",
        ):
            self.assertNotIn(removed_key, self.bind_map)

        self.assertEqual(self.bind_map.get("Mod+W"), "close-window;")
        self.assertEqual(self.bind_map.get("Mod+Return"), 'spawn "ghostty";')
        self.assertEqual(
            self.bind_map.get("Mod+Space"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "launcher" "toggle";',
        )
        self.assertEqual(
            self.bind_map.get("Mod+Alt+Space"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "palette" "toggle";',
        )
        self.assertEqual(
            self.bind_map.get("Mod+Shift+P"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "palette" "toggle";',
        )
        self.assertEqual(
            self.bind_map.get("Mod+K"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "keys" "toggle";',
        )
        self.assertEqual(
            self.bind_map.get("Mod+Shift+Space"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "bar" "toggle";',
        )
        self.assertEqual(
            self.bind_map.get("Mod+Comma"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "settings" "toggle";',
        )
        self.assertEqual(
            self.bind_map.get("Mod+Tab"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "spaces" "toggle";',
        )
        self.assertEqual(self.bind_map.get("Mod+O"), "toggle-overview;")
        self.assertEqual(
            self.bind_map.get("Mod+Shift+N"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "notifications" "clear";',
        )
        self.assertEqual(
            self.bind_map.get("Mod+Escape"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "lock" "lock";',
        )
        self.assertEqual(
            self.bind_map.get("Mod+Ctrl+L"),
            'spawn "qs" "-c" "veyra" "ipc" "call" "lock" "lock";',
        )

    def test_default_workspace_order(self) -> None:
        from cli.desktop import layout
        config = layout({})
        desks = re.findall(r'^workspace "([^"]+)"', config, re.MULTILINE)
        self.assertEqual(desks, ["Desk 1", "Desk 2", "Desk 3", "Desk 4"])

    def test_window_column_navigation_and_workspaces(self) -> None:
        expected = {
            "Mod+T": "toggle-window-floating;",
            "Mod+F": "fullscreen-window;",
            "Mod+Alt+F": "maximize-column;",
            "Mod+R": "switch-preset-column-width;",
            "Mod+Shift+C": "center-column;",
            "Mod+BracketLeft": "consume-or-expel-window-left;",
            "Mod+BracketRight": "consume-or-expel-window-right;",
            "Mod+Minus": 'set-column-width "-10%";',
            "Mod+Equal": 'set-column-width "+10%";',
            "Mod+Left": "focus-column-left;",
            "Mod+Right": "focus-column-right;",
            "Mod+Down": "focus-workspace-down;",
            "Mod+Up": "focus-workspace-up;",
            "Mod+Shift+Left": "move-column-left;",
            "Mod+Shift+Right": "move-column-right;",
            "Mod+Shift+Down": "move-column-to-workspace-down;",
            "Mod+Shift+Up": "move-column-to-workspace-up;",
            "Mod+Page_Down": "focus-workspace-down;",
            "Mod+Page_Up": "focus-workspace-up;",
            "Print": "screenshot;",
            "Mod+Shift+S": "screenshot;",
            "Shift+Print": "screenshot-screen;",
            "Alt+Print": "screenshot-window;",
            "Mod+Shift+E": "quit;",
        }
        for key, action in expected.items():
            self.assertEqual(self.bind_map.get(key), action, f"Mismatch for {key}")

        for idx in range(1, 10):
            self.assertEqual(self.bind_map.get(f"Mod+{idx}"), f"focus-workspace {idx};")
            self.assertEqual(
                self.bind_map.get(f"Mod+Shift+{idx}"),
                f"move-column-to-workspace {idx};",
            )

        for hw_key in (
            "XF86AudioRaiseVolume",
            "XF86AudioLowerVolume",
            "XF86AudioMute",
            "XF86MonBrightnessUp",
            "XF86MonBrightnessDown",
        ):
            self.assertIn(hw_key, self.bind_map)


class TestCommandPaletteAndOverlays(unittest.TestCase):
    def test_shared_search_panel(self) -> None:
        source = (PALETTE_QML_PATH.parent / "SearchPanel.qml").read_text(encoding="utf-8")
        self.assertIn("Ui.Badge", source)
        self.assertIn("Qt.Key_N", source)
        self.assertIn("Qt.Key_P", source)

    def test_palette_command_icons_exist(self) -> None:
        source = PALETTE_QML_PATH.read_text(encoding="utf-8")
        commands = source.split("readonly property var commands: [", 1)[1].split("\n    ]", 1)[0]
        icons = re.findall(r'\bglyph: "([^"]+)"', commands)
        self.assertEqual(len(icons), len(re.findall(r'\blabel: "', commands)))
        for name in icons:
            self.assertTrue((REPO_ROOT / "shell/icons" / f"{name}.svg").is_file(), name)

    def test_command_palette_qml_structure(self) -> None:
        self.assertTrue(PALETTE_QML_PATH.is_file())
        source = PALETTE_QML_PATH.read_text(encoding="utf-8")

        self.assertIn("WlrLayershell.layer: WlrLayer.Overlay", source)
        self.assertIn("WlrLayershell.keyboardFocus:", source)
        self.assertIn("SearchPanel {", source)

        for category in ("Panel", "Window", "Theme", "Layout", "Snapshot", "System"):
            self.assertIn(f'category: "{category}"', source)

        self.assertIn('label: "Learn Hotkeys"', source)
        self.assertIn('shortcut: "Super+K"', source)
        self.assertIn('label: "Toggle Top Bar"', source)
        self.assertIn('shortcut: "Super+Shift+Space"', source)
        self.assertIn('shortcut: "Super+T"', source)
        self.assertIn('shortcut: "Super+Alt+F"', source)
        self.assertNotIn('shortcut: "Super+V"', source)

        for preset_name in THEME_PRESETS:
            self.assertIn(f'["theme", "preset", "{preset_name}"]', source)

        for layout_name in CONFIG_PRESETS:
            self.assertIn(f'["config", "preset", "{layout_name}"]', source)

        self.assertIn('["snapshot", "create", "manual"]', source)

    def test_keybindings_overlay_qml_structure(self) -> None:
        self.assertTrue(KEYBINDINGS_QML_PATH.is_file())
        source = KEYBINDINGS_QML_PATH.read_text(encoding="utf-8")

        self.assertIn("WlrLayershell.layer: WlrLayer.Overlay", source)
        self.assertIn("WlrLayershell.keyboardFocus:", source)
        self.assertIn("SearchPanel {", source)

        for category in (
            "Core",
            "Windows",
            "Workspaces",
            "Panels & Tools",
            "Capture & Media",
            "System",
        ):
            self.assertIn(f'category: "{category}"', source)

        for key_label in (
            "Super+K",
            "Super+Shift+Space",
            "Super+T",
            "Super+F",
            "Super+Alt+F",
        ):
            self.assertIn(key_label, source)

    def test_shell_wires_palette_keys_and_bar_ipc_targets(self) -> None:
        source = SHELL_QML_PATH.read_text(encoding="utf-8")
        self.assertIn("CommandPalette {", source)
        self.assertIn("KeybindingsOverlay {", source)
        self.assertIn("property bool barVisible:", source)
        self.assertIn('target: "palette"', source)
        self.assertIn('target: "keys"', source)
        self.assertIn('target: "bar"', source)
        self.assertIn("function toggle(): void", source)
        self.assertIn("function open(): void", source)
        self.assertIn("function close(): void", source)
        self.assertIn("function show(): void", source)
        self.assertIn("function hide(): void", source)

    def test_search_models_do_not_store_raw_desktop_entries(self) -> None:
        launcher_source = (REPO_ROOT / "shell" / "components" / "Launcher.qml").read_text(encoding="utf-8")
        palette_source = PALETTE_QML_PATH.read_text(encoding="utf-8")
        search_panel_source = (REPO_ROOT / "shell" / "components" / "SearchPanel.qml").read_text(encoding="utf-8")

        for name, src in (
            ("Launcher.qml", launcher_source),
            ("CommandPalette.qml", palette_source),
            ("SearchPanel.qml", search_panel_source),
        ):
            self.assertNotIn("application:", src, f"{name} must not store raw DesktopEntry objects")
            self.assertIsNone(
                re.search(r"\.(?:application)\b", src),
                f"{name} must not dereference raw DesktopEntry objects",
            )

        self.assertIn("appId:", launcher_source)
        self.assertIn("DesktopEntries.byId", launcher_source)
        self.assertIn("appId:", palette_source)
        self.assertIn("DesktopEntries.byId", palette_source)
        self.assertIn("modelData.appId", search_panel_source)


if __name__ == "__main__":
    unittest.main()
