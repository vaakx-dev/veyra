from __future__ import annotations

import re


def render_greetd_config() -> str:
    return (
        "[terminal]\n"
        "vt = 1\n"
        "\n"
        "[default_session]\n"
        "command = \"sh -c 'exec niri -c /etc/greetd/niri.kdl -- quickshell -p /opt/veyra/shell/Greeter.qml >/dev/null 2>&1'\"\n"
        'user = "greeter"\n'
    )


def render_greetd_pam_config() -> str:
    return (
        "auth       include      system-local-login\n"
        "auth       optional     pam_gnome_keyring.so\n"
        "account    include      system-local-login\n"
        "password   include      system-local-login\n"
        "session    include      system-local-login\n"
        "session    optional     pam_gnome_keyring.so auto_start\n"
    )


def render_greetd_service_dropin() -> str:
    return (
        "[Unit]\n"
        "Conflicts=getty@tty1.service\n"
        "\n"
        "[Service]\n"
        "StandardOutput=null\n"
        "StandardError=journal\n"
        "TTYReset=no\n"
        "TTYVHangup=no\n"
        "TTYVTDisallocate=no\n"
    )


def render_greeter_niri_config() -> str:
    return (
        "layout {\n"
        "    gaps 0\n"
        '    background-color "#09090b"\n'
        "    focus-ring { off; }\n"
        "    border { off; }\n"
        "}\n"
        "prefer-no-csd\n"
        "hotkey-overlay { skip-at-startup; }\n"
        "environment {\n"
        '    XDG_CURRENT_DESKTOP "niri"\n'
        '    XDG_SESSION_TYPE "wayland"\n'
        '    QT_QPA_PLATFORM "wayland"\n'
        "}\n"
    )


def strip_fstab_subvolid(fstab_text: str) -> str:
    cleaned = re.sub(r"subvolid=[^,\s]+,", "", fstab_text)
    return re.sub(r",subvolid=[^,\s]+", "", cleaned)


def enable_locale_in_gen(locale_gen_text: str, locale: str) -> str:
    commented_re = re.compile(rf"^#\s*({re.escape(locale)}(?:\s+.*)?)$")
    active_re = re.compile(rf"^{re.escape(locale)}(?:\s+.*)?$")
    lines_out: list[str] = []
    found = False

    for line in locale_gen_text.splitlines():
        stripped = line.strip()
        if active_re.match(stripped):
            found = True
            lines_out.append(line)
            continue
        match = commented_re.match(stripped)
        if match:
            found = True
            lines_out.append(match.group(1))
            continue
        lines_out.append(line)

    if not found:
        suffix = "" if " " in locale.strip() else " UTF-8"
        lines_out.append(f"{locale.strip()}{suffix}")

    return "\n".join(lines_out) + "\n"


def configure_mkinitcpio_fast_compression(mkinitcpio_text: str) -> str:
    out: list[str] = []
    set_comp = False
    set_opts = False

    for line in mkinitcpio_text.splitlines():
        if re.match(r"^\s*#?\s*COMPRESSION\s*=", line):
            if not set_comp:
                out.append('COMPRESSION="zstd"')
                set_comp = True
            continue
        if re.match(r"^\s*#?\s*COMPRESSION_OPTIONS\s*=", line):
            if not set_opts:
                out.append("COMPRESSION_OPTIONS=(-T0 --fast)")
                set_opts = True
            continue
        out.append(line)

    if not set_comp:
        out.append('COMPRESSION="zstd"')
    if not set_opts:
        out.append("COMPRESSION_OPTIONS=(-T0 --fast)")
    return "\n".join(out) + "\n"


def add_mkinitcpio_modules(mkinitcpio_text: str, modules: tuple[str, ...]) -> str:
    if not modules:
        return mkinitcpio_text
    pattern = re.compile(r"^MODULES=\(([^)]*)\)", re.MULTILINE)
    match = pattern.search(mkinitcpio_text)
    if not match:
        suffix = "" if mkinitcpio_text.endswith("\n") or not mkinitcpio_text else "\n"
        return f"{mkinitcpio_text}{suffix}MODULES=({' '.join(modules)})\n"

    merged = list(match.group(1).split())
    for mod in modules:
        if mod not in merged:
            merged.append(mod)
    replacement = f"MODULES=({' '.join(merged)})"
    return mkinitcpio_text[: match.start()] + replacement + mkinitcpio_text[match.end() :]
