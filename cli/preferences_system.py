from __future__ import annotations

import re
from collections.abc import Callable
from urllib.parse import urlsplit

from cli.process import read, run

SCHEMAS = {
    "camera": ("org.gnome.desktop.privacy", "disable-camera"),
    "microphone": ("org.gnome.desktop.privacy", "disable-microphone"),
    "location": ("org.gnome.system.location", "enabled"),
    "systemSounds": ("org.gnome.desktop.sound", "event-sounds"),
    "proxy": ("org.gnome.system.proxy", "mode"),
    "proxyHost": ("org.gnome.system.proxy.http", "host"),
    "proxyPort": ("org.gnome.system.proxy.http", "port"),
    "proxyUrl": ("org.gnome.system.proxy", "autoconfig-url"),
}


def read_schema(schema: tuple[str, str]) -> str | None:
    if read("gsettings", "writable", *schema) == "true":
        return read("gsettings", "get", *schema).strip("'")
    return None


def _validate_schema_value(key: str, value: str) -> None:
    if key == "proxy":
        if value not in ("none", "auto", "manual"):
            raise ValueError("Invalid proxy type")
    elif key == "proxyHost":
        if not re.fullmatch(r"[a-zA-Z0-9.-]+", value):
            raise ValueError("Enter a hostname")
    elif key == "proxyPort":
        try:
            port = int(value)
        except ValueError as exc:
            raise ValueError("Enter a valid port") from exc
        if not 1 <= port <= 65535:
            raise ValueError("Enter a valid port")
    elif key == "proxyUrl":
        if urlsplit(value).scheme not in ("http", "https"):
            raise ValueError("Enter a valid proxy URL")
    elif value not in ("true", "false"):
        raise ValueError("Invalid switch")


def system_change(key: str, value: str, *, run_cmd: Callable[..., str] = run) -> None:
    if key in ("stickykeys-enable", "slowkeys-enable") and value in ("true", "false"):
        run_cmd("gsettings", "set", "org.gnome.desktop.a11y.keyboard", key, value)
    elif key in SCHEMAS:
        _validate_schema_value(key, value)
        run_cmd("gsettings", "set", *SCHEMAS[key], value)
    elif key == "hostname" and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9.-]{0,62}", value):
        run_cmd("hostnamectl", "set-hostname", value, timeout=100)
    elif key == "timezone" and value in run_cmd("timedatectl", "list-timezones").splitlines():
        run_cmd("timedatectl", "set-timezone", value, timeout=100)
    elif key == "ntp" and value in ("true", "false"):
        run_cmd("timedatectl", "set-ntp", value, timeout=100)
    elif key in ("LANG", "LC_TIME", "LC_MEASUREMENT") and value in run_cmd("locale", "-a").splitlines():
        run_cmd("localectl", "set-locale", key + "=" + value, timeout=100)
    else:
        raise ValueError("Unsupported value")
