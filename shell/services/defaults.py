"""Read registered desktop handlers and change the selected association via GIO."""
import json
import os
import re
import subprocess
import sys

GROUPS = {
    "Browser": ["x-scheme-handler/https", "x-scheme-handler/http", "text/html"],
    "Text editor": ["text/plain"],
    "File manager": ["inode/directory"],
    "PDF viewer": ["application/pdf"],
    "Image viewer": ["image/png", "image/jpeg"],
    "Email": ["x-scheme-handler/mailto"],
}


def handlers(label):
    mime = GROUPS[label][0]
    text = subprocess.check_output(["gio", "mime", mime], env=dict(os.environ, LC_ALL="C"), text=True)
    ids = list(dict.fromkeys(re.findall(r"^\s+([^\s/]+\.desktop)$", text, re.M)))
    current = text.partition("\n")[0].partition(": ")[2]
    if current and current not in ids:
        ids.insert(0, current)
    apps = {app.removesuffix(".desktop").split(".")[-1]: app for app in ids}
    if len(apps) != len(ids):
        apps = {app.removesuffix(".desktop"): app for app in ids}
    return dict(label=label, apps=apps, current=next((k for k,v in apps.items() if v == current), "Unset"))


if __name__ == "__main__":
    if len(sys.argv) == 1:
        print(json.dumps([group for label in GROUPS if (group := handlers(label))["apps"]]))
    else:
        label, app = sys.argv[1:]
        if app not in handlers(label)["apps"].values():
            sys.exit(1)
        for mime in GROUPS[label]:
            subprocess.run(["gio", "mime", mime, app], check=True)
