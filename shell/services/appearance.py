import os
import subprocess
import sys
from pathlib import Path

directory = Path(sys.argv[1])
terminal = directory / "ghostty-appearance"
rules = directory / "niri-appearance.kdl"
pending = directory / "welcome-pending"
modes = {"opaque": "1", "transparent": "0.88", "glassy": "0.76"}


def write(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(f".{os.getpid()}.tmp")
    tmp.write_text(content)
    tmp.replace(path)


action = sys.argv[2]
if action == "status":
    current = terminal.read_text().strip() if terminal.exists() else ""
    mode = next((key for key, value in modes.items() if current == f"background-opacity = {value}"), "opaque")
    print(mode, int(pending.exists()))
elif action == "dismiss":
    pending.unlink(missing_ok=True)
else:
    opacity = modes[action]
    blur = "true" if action == "glassy" else "false"
    write(rules, f"""window-rule {{
    match app-id="^com[.]mitchellh[.]ghostty$"
    draw-border-with-background false
    background-effect {{
        xray true
        blur {blur}
    }}
}}
""")
    write(terminal, f"background-opacity = {opacity}\n")
    subprocess.run(["pkill", "--require-handler", "-USR2", "-u", str(os.getuid()), "-x", "ghostty"], check=False)
    print(action, 0)
