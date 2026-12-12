"""Generate the desktop fragments owned by Settings. Leave niri.kdl untouched."""
import re
import subprocess
import tempfile

from cli.paths import REPO_ROOT, atomic_write_json, atomic_write_text, load_user_override, user_config_dir


def layout(settings):
    desktop = settings.get("desktop", {})
    count = desktop.get("workspaces", 4)
    if not isinstance(count,int) or not 1 <= count <= 9:
        count = 4
    center = desktop.get("center", "never")
    if center not in ("never", "always", "on-overflow"):
        center = "never"
    cursor = 40 if settings.get("accessibility", {}).get("cursor",False) else 24
    lines = [f'workspace "Desk {n+1}"' for n in range(count)]
    lines += [f'layout {{ center-focused-column "{center}"; }}', f'cursor {{ xcursor-size {cursor}; }}']
    return "\n".join(lines)+"\n"


TEMPLATE = REPO_ROOT / "desktop/niri/shortcuts.kdl"
KEY = re.compile(r"^    ([A-Za-z0-9_+]+) (.*)$", re.M)


def bindings():
    saved = load_user_override("shortcuts.json")
    rows = []
    for default, body in KEY.findall(TEMPLATE.read_text()):
        title = body.split("{ ",1)[-1].split(";",1)[0].strip()
        if 'ipc" "call"' in title:
            title = title.split('"call"')[-1].replace('"','').strip()
        elif 'hotkey-overlay-title="' in body:
            title = body.split('hotkey-overlay-title="')[1].split('"')[0]
        elif title.startswith("spawn"):
            title = {"Mod+Return":"Open terminal","XF86AudioRaiseVolume":"Volume up","XF86AudioLowerVolume":"Volume down",
                     "XF86AudioMute":"Mute","XF86MonBrightnessUp":"Brightness up","XF86MonBrightnessDown":"Brightness down"}.get(default,default)
        rows.append(dict(label=title.replace("-"," ").capitalize(), default=default, value=saved.get(default,default)))
    return rows


def render_shortcuts(saved):
    used = set()
    def replace(match):
        key = saved.get(match[1],match[1])
        if not isinstance(key,str) or not re.fullmatch(r"(?:[A-Za-z]+\+)*[A-Za-z0-9_]+",key):
            raise ValueError("Use a shortcut such as Super+Shift+K")
        chord = tuple(sorted(key.lower().split("+")[:-1]))+(key.lower().split("+")[-1],)
        if chord in used:
            raise ValueError("That shortcut is already in use")
        used.add(chord)
        return f"    {key} {match[2]}"
    return KEY.sub(replace,TEMPLATE.read_text())


def sync_shortcuts():
    atomic_write_text(user_config_dir()/"niri-shortcuts.kdl",render_shortcuts(load_user_override("shortcuts.json")))


def change_shortcut(default, value):
    if default not in {item["default"] for item in bindings()}:
        raise ValueError("Unknown shortcut")
    saved = load_user_override("shortcuts.json")
    value = re.sub(r"(?i)\bsuper\+", "Mod+", value.strip())
    if not value or value == default:
        saved.pop(default,None)
    else:
        saved[default] = value
    content = render_shortcuts(saved)
    with tempfile.NamedTemporaryFile(mode="w", suffix=".kdl") as temp:
        temp.write(content)
        temp.flush()
        if subprocess.run(["niri","validate","-c",temp.name], capture_output=True,timeout=5).returncode:
            raise ValueError("Niri rejected this shortcut. Check the key name and modifiers.")
    atomic_write_json(user_config_dir()/"shortcuts.json",saved)
    atomic_write_text(user_config_dir()/"niri-shortcuts.kdl",content)
