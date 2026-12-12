from __future__ import annotations

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
GREETER_AUTH_PATH = REPO_ROOT / "shell" / "components" / "GreeterAuth.qml"


def _extract_resolve_session_command(source: str) -> str:
    match = re.search(
        r"function\s+resolveSessionCommand\s*\(\s*\)\s*\{(?P<body>[^}]*\{[^}]*\}[^}]*|[^}]*)\}",
        source,
        re.DOTALL,
    )
    if match is None:
        raise AssertionError("resolveSessionCommand() not found in GreeterAuth.qml")
    return match.group(0)


class TestGreeterAuth(unittest.TestCase):
    def test_resolve_session_command_returns_direct_niri_session_without_sh_c(self) -> None:
        source = GREETER_AUTH_PATH.read_text(encoding="utf-8")
        fn_block = _extract_resolve_session_command(source)
        self.assertNotIn('"sh"', fn_block)
        self.assertNotIn("'-c'", fn_block)
        self.assertNotIn('"-c"', fn_block)
        self.assertNotIn("sh -c", fn_block)
        self.assertIn('"niri-session"', fn_block)
        self.assertIn("return [target]", fn_block)
        self.assertIn('return ["ghostty"]', fn_block)


if __name__ == "__main__":
    unittest.main()
