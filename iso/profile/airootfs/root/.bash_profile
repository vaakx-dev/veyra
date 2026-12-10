if [[ -z "${DISPLAY:-}" ]] && [[ "$(tty 2>/dev/null || true)" == "/dev/tty1" ]]; then
  printf '\n'
  printf '  VEYRA LINUX LIVE\n'
  printf '  Type exit to return to a root shell.\n\n'
  if command -v veyra-install >/dev/null 2>&1; then
    veyra-install
  fi
fi
