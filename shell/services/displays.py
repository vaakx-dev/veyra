"""Preview Niri output changes. Commit only on confirmation from the Settings window."""
import json
import os
import re
import select
import signal
import subprocess
import sys
from pathlib import Path

ROTATIONS = {"Normal": "normal", "_90": "90", "_180": "180", "_270": "270",
             "Flipped": "flipped", "Flipped90": "flipped-90",
             "Flipped180": "flipped-180", "Flipped270": "flipped-270"}


def niri(*args):
    return subprocess.check_output(["niri", "msg", *args], text=True, timeout=4)


def snapshot():
    displays = []
    for name, output in json.loads(niri("-j", "outputs")).items():
        logical = output.get("logical")
        if not logical or output["current_mode"] is None or not re.fullmatch(r"[A-Za-z0-9-]+", name):
            continue
        modes = [f'{m["width"]}x{m["height"]}@{m["refresh_rate"] / 1000:g}' for m in output["modes"]]
        transform = ROTATIONS.get(logical["transform"], logical["transform"].lower())
        displays.append(dict(name=name, modes=modes, mode=modes[output["current_mode"]],
                             scale=str(round(logical["scale"] * 100)), transform=transform))
    return sorted(displays, key=lambda d: d["name"])


def save(path, name, settings):
    prefix = f'output "{name}" '
    lines = path.read_text().splitlines() if path.exists() else []
    lines = [line for line in lines if not line.startswith(prefix)]
    lines.append(prefix + '{ scale ' + settings["scale"] + '; mode "' + settings["mode"]
                 + '"; transform "' + settings["transform"] + '"; }')
    tmp = path.with_suffix(f".{os.getpid()}.tmp")
    try:
        tmp.write_text("\n".join(lines) + "\n")
        niri_config = ["niri", "validate", "-c", str(tmp)]
        subprocess.run(niri_config, check=True, timeout=4, stdout=subprocess.DEVNULL)
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)


def preview(path, name, percent, mode, transform):
    old = next(item for item in snapshot() if item["name"] == name)
    if (percent not in ("100", "110", "125", "150", "175", "200", old["scale"])
            or mode not in old["modes"] or transform not in ROTATIONS.values()):
        raise ValueError("Unsupported display settings")
    old["scale"] = f'{int(old["scale"]) / 100:g}'
    new = dict(mode=mode, transform=transform, scale=f"{int(percent) / 100:g}")
    changed = []
    try:
        for key, value in new.items():
            if value != old[key]:
                changed.append(key)
                niri("output", name, key, value)
        print("ready", flush=True)
        if select.select([sys.stdin], [], [], 15)[0] and sys.stdin.readline().strip() == "keep":
            save(path, name, new)
            changed.clear()
    finally:
        for key in reversed(changed):
            try:
                niri("output", name, key, old[key])
            except (OSError, subprocess.SubprocessError) as exc:
                print(exc, file=sys.stderr)


if __name__ == "__main__":
    if len(sys.argv) == 1:
        print(json.dumps(snapshot()))
    else:
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
        preview(Path(sys.argv[1]) / "niri-display-settings.kdl", *sys.argv[2:])
