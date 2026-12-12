import re
import subprocess
import tempfile

from cli.paths import (
    REPO_ROOT,
    atomic_write_json,
    atomic_write_text,
    load_resolved,
    load_user_override,
    user_config_dir,
)


def render_input(settings: dict) -> str:
    options = settings.get("input", {})
    follow_mouse = settings.get("desktop", {}).get("focus", True)
    focus = 'focus-follows-mouse max-scroll-amount="0%"' if follow_mouse else ""
    if not isinstance(options, dict):
        options = {}

    def number(key: str, default: int, low: int, high: int) -> int:
        value = options.get(key)
        return value if type(value) is int and low <= value <= high else default

    pad = [
        item
        for key, item in (("tap", "tap"), ("natural", "natural-scroll"), ("dwt", "dwt"))
        if options.get(key, True)
    ]
    speed = number("pointerSpeed", 50, 0, 100) / 50 - 1
    rate = number("repeatRate", 35, 1, 100)
    delay = number("repeatDelay", 250, 100, 1000)
    keyboard_layout = options.get("layout", "us")
    if keyboard_layout not in ("us", "gb", "de", "fr", "es"):
        keyboard_layout = "us"
    mouse = ['accel-profile "flat"'] if options.get("acceleration") is False else []
    if options.get("leftHanded"):
        mouse.append("left-handed")
    return f'''input {{
    {focus}
    keyboard {{
        xkb {{ layout "{keyboard_layout}"; }}
        repeat-delay {delay}
        repeat-rate {rate}
    }}
    touchpad {{
        {"; ".join(pad)}{";" if pad else ""}
        accel-speed {speed:.2f}
    }}
    mouse {{
        accel-speed {speed:.2f}
        {"; ".join(mouse)}{";" if mouse else ""}
    }}
}}
'''


def sync_input_settings() -> None:
    settings = load_resolved("config.json")
    atomic_write_text(user_config_dir() / "niri-input.kdl", render_input(settings) + layout(settings))


def layout(settings: dict) -> str:
    desktop = settings.get("desktop", {})
    count = desktop.get("workspaces", 4)
    if not isinstance(count, int) or not 1 <= count <= 9:
        count = 4
    center = desktop.get("center", "never")
    if center not in ("never", "always", "on-overflow"):
        center = "never"
    cursor = 40 if settings.get("accessibility", {}).get("cursor", False) else 24
    lines = [f'workspace "Desk {n + 1}"' for n in range(count)]
    lines += [f'layout {{ center-focused-column "{center}"; }}', f"cursor {{ xcursor-size {cursor}; }}"]
    return "\n".join(lines) + "\n"


TEMPLATE = REPO_ROOT / "desktop/niri/shortcuts.kdl"
KEY = re.compile(r"^    ([A-Za-z0-9_+]+) (.*)$", re.MULTILINE)


def bindings():
    saved = load_user_override("shortcuts.json")
    rows = []
    for default, body in KEY.findall(TEMPLATE.read_text()):
        title = body.split("{ ", 1)[-1].split(";", 1)[0].strip()
        if 'ipc" "call"' in title:
            title = title.split('"call"')[-1].replace('"', "").strip()
        elif 'hotkey-overlay-title="' in body:
            title = body.split('hotkey-overlay-title="')[1].split('"')[0]
        elif title.startswith("spawn"):
            title = {
                "Mod+Return": "Open terminal",
                "XF86AudioRaiseVolume": "Volume up",
                "XF86AudioLowerVolume": "Volume down",
                "XF86AudioMute": "Mute",
                "XF86MonBrightnessUp": "Brightness up",
                "XF86MonBrightnessDown": "Brightness down",
            }.get(default, default)
        rows.append(
            {
                "label": title.replace("-", " ").capitalize(),
                "default": default,
                "value": saved.get(default, default),
            }
        )
    return rows


def render_shortcuts(saved):
    used = set()

    def replace(match):
        key = saved.get(match[1], match[1])
        if not isinstance(key, str) or not re.fullmatch(r"(?:[A-Za-z]+\+)*[A-Za-z0-9_]+", key):
            raise ValueError("Use a shortcut such as Super+Shift+K")
        *modifiers, symbol = key.lower().split("+")
        chord = (*sorted(modifiers), symbol)
        if chord in used:
            raise ValueError("That shortcut is already in use")
        used.add(chord)
        return f"    {key} {match[2]}"

    return KEY.sub(replace, TEMPLATE.read_text())


def sync_shortcuts():
    atomic_write_text(
        user_config_dir() / "niri-shortcuts.kdl", render_shortcuts(load_user_override("shortcuts.json"))
    )


def change_shortcut(default, value):
    if default not in {key for key, _ in KEY.findall(TEMPLATE.read_text())}:
        raise ValueError("Unknown shortcut")
    saved = load_user_override("shortcuts.json")
    value = re.sub(r"(?i)\bsuper\+", "Mod+", value.strip())
    if not value or value == default:
        saved.pop(default, None)
    else:
        saved[default] = value
    content = render_shortcuts(saved)
    with tempfile.NamedTemporaryFile(mode="w", suffix=".kdl") as temp:
        temp.write(content)
        temp.flush()
        if subprocess.run(
            ["niri", "validate", "-c", temp.name], capture_output=True, timeout=5, check=False
        ).returncode:
            raise ValueError("Niri rejected this shortcut. Check the key name and modifiers.")
    atomic_write_json(user_config_dir() / "shortcuts.json", saved)
    atomic_write_text(user_config_dir() / "niri-shortcuts.kdl", content)
