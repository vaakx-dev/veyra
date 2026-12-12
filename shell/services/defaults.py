"""Read registered desktop handlers and change the selected association via GIO."""
import configparser
import json
import os
import re
import subprocess
import sys
from pathlib import Path

GROUPS = {
    "Browser": ["x-scheme-handler/https", "x-scheme-handler/http", "text/html"],
    "Text editor": ["text/plain"],
    "File manager": ["inode/directory"],
    "PDF viewer": ["application/pdf"],
    "Image viewer": ["image/png", "image/jpeg"],
    "Email": ["x-scheme-handler/mailto"],
}


def desktop_info(app):
    home = os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share"
    dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    for root in (home, *dirs.split(":")):
        path = Path(root) / "applications" / app
        if not path.is_file():
            continue
        entry = configparser.ConfigParser(interpolation=None, strict=False)
        try:
            entry.read(path, encoding="utf-8")
            desktop = entry["Desktop Entry"]
            name = desktop["Name"].strip()
            command = desktop.get("Exec", "").strip()
            return name, command or app, desktop.getboolean("NoDisplay", False)
        except (KeyError, ValueError, configparser.Error):
            break
    return app.removesuffix(".desktop"), app, False


def choices(ids, current):
    # Some packages register a hidden compatibility ID alongside the launcher.
    groups = {}
    for app in ids:
        name, command, hidden = desktop_info(app)
        groups.setdefault((name, command), []).append((hidden, app))

    apps = {}
    selected = "Unset"
    for (name, _), aliases in groups.items():
        hidden, app = min(aliases)
        active = any(alias == current for _, alias in aliases)
        if hidden and not active:
            continue
        if name in apps:
            name = f"{name} ({app.removesuffix('.desktop')})"
        apps[name] = app
        if active:
            selected = name
    return apps, selected


def handlers(label):
    mime = GROUPS[label][0]
    text = subprocess.check_output(["gio", "mime", mime], env=dict(os.environ, LC_ALL="C"), text=True)
    ids = list(dict.fromkeys(re.findall(r"^\s+([^\s/]+\.desktop)$", text, re.M)))
    current = text.partition("\n")[0].partition(": ")[2]
    if current and current not in ids:
        ids.insert(0, current)
    apps, selected = choices(ids, current)
    return dict(label=label, apps=apps, current=selected)


if __name__ == "__main__":
    if len(sys.argv) == 1:
        print(json.dumps([group for label in GROUPS if (group := handlers(label))["apps"]]))
    else:
        label, app = sys.argv[1:]
        if app not in handlers(label)["apps"].values():
            sys.exit(1)
        for mime in GROUPS[label]:
            subprocess.run(["gio", "mime", mime, app], check=True)
