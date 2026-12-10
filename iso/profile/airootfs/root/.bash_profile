if [[ -z "${WAYLAND_DISPLAY:-}" ]] && [[ "$(tty 2>/dev/null || true)" == "/dev/tty1" ]]; then
  export LANG=C.UTF-8
  clear
  export XDG_RUNTIME_DIR="/run/user/$(id -u)"
  mkdir -p "${XDG_RUNTIME_DIR}"
  chmod 700 "${XDG_RUNTIME_DIR}"

  if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --quiet; then
    export WLR_NO_HARDWARE_CURSORS=1
  fi

  rm -f /tmp/veyra-tui-fallback

  rc=1
  if command -v niri >/dev/null 2>&1 && command -v quickshell >/dev/null 2>&1 && [[ -x /opt/veyra/iso/live-session.sh ]]; then
    niri -c /opt/veyra/iso/live-niri.kdl -- /opt/veyra/iso/live-session.sh >/tmp/veyra-niri.log 2>&1
    rc=$?
  fi

  if [[ "${rc}" -ne 0 ]] || [[ -f /tmp/veyra-tui-fallback ]]; then
    rm -f /tmp/veyra-tui-fallback
    printf '\033c'
    if command -v veyra-install >/dev/null 2>&1; then
      veyra-install --tui
    fi
  fi
fi
