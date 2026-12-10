#!/usr/bin/env bash
set -uo pipefail

export LANG=C.UTF-8

has_output=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if niri msg outputs 2>/dev/null | grep -q '^Output '; then
    has_output=1
    break
  fi
  sleep 0.2
done

if [[ "${has_output}" -eq 0 ]]; then
  touch /tmp/veyra-tui-fallback
  niri msg action quit --skip-confirmation >/dev/null 2>&1 || true
  exit 1
fi

quickshell -p /opt/veyra/shell/Onboarding.qml
rc=$?

if [[ "${rc}" -ne 0 ]]; then
  touch /tmp/veyra-tui-fallback
fi

niri msg action quit --skip-confirmation >/dev/null 2>&1 || true
exit "${rc}"
