#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROFILE_SRC="${SCRIPT_DIR}/profile"
WORK_DIR="${SCRIPT_DIR}/work"
OUT_DIR="${SCRIPT_DIR}/out"
LOCAL_REPO_DIR="${VEYRA_LOCAL_REPO:-}"
CHECK_ONLY=0
DRY_RUN=0

PAYLOAD_DIRS=(
  "base"
  "apps"
  "cli"
  "config"
  "desktop"
  "shell"
  "spaces"
  "installer"
  "agents"
)

REQUIRED_PROFILE_FILES=(
  "profiledef.sh"
  "packages.x86_64"
  "pacman.conf"
  "airootfs/etc/hostname"
  "airootfs/etc/locale.conf"
  "airootfs/etc/vconsole.conf"
  "airootfs/etc/pacman.d/mirrorlist"
  "airootfs/etc/greetd/config.toml"
  "airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf"
  "airootfs/etc/systemd/system/pacman-init.service"
  "airootfs/root/.bash_profile"
  "efiboot/loader/loader.conf"
  "efiboot/loader/entries/01-veyra-live.conf"
  "syslinux/syslinux.cfg"
)

REQUIRED_EXTRA_FILES=(
  "iso/live-niri.kdl"
  "iso/live-session.sh"
  "shell/Onboarding.qml"
  "shell/Greeter.qml"
  "agents/AGENTS.md"
)

usage() {
  cat <<'EOF'
Usage: iso/build.sh [OPTIONS]

Options:
  --check           Validate profile and payload layout without building
  --dry-run         Validate layout and print staging + mkarchiso commands
  --work-dir DIR    Working directory for staged profile and archiso work
  --out-dir DIR     Output directory for generated ISO image
  --local-repo DIR  Directory containing veyra-local.db.tar.gz and .pkg.tar.zst packages
  -h, --help        Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --check)
      CHECK_ONLY=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --work-dir)
      WORK_DIR="$2"
      shift 2
      ;;
    --out-dir)
      OUT_DIR="$2"
      shift 2
      ;;
    --local-repo)
      LOCAL_REPO_DIR="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown option: %s\n' "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

missing=0

for rel in "${REQUIRED_PROFILE_FILES[@]}"; do
  if [[ ! -f "${PROFILE_SRC}/${rel}" ]]; then
    printf 'Missing profile file: %s\n' "${PROFILE_SRC}/${rel}" >&2
    missing=1
  fi
done

for rel in "${REQUIRED_EXTRA_FILES[@]}"; do
  if [[ ! -f "${REPO_ROOT}/${rel}" ]]; then
    printf 'Missing required file: %s\n' "${REPO_ROOT}/${rel}" >&2
    missing=1
  fi
done

for dir in "${PAYLOAD_DIRS[@]}"; do
  if [[ ! -d "${REPO_ROOT}/${dir}" ]]; then
    printf 'Missing payload directory: %s\n' "${REPO_ROOT}/${dir}" >&2
    missing=1
  fi
done

if [[ "${missing}" -ne 0 ]]; then
  exit 1
fi

if [[ -z "${LOCAL_REPO_DIR}" ]] && [[ -f "/tmp/veyra-repo/veyra-local.db.tar.gz" ]]; then
  LOCAL_REPO_DIR="/tmp/veyra-repo"
fi

STAGING_PROFILE="${WORK_DIR}/profile"
ARCHISO_WORK="${WORK_DIR}/archiso"

if [[ "${CHECK_ONLY}" -eq 1 ]]; then
  printf 'Profile validation passed: %s\n' "${PROFILE_SRC}"
  if [[ -n "${LOCAL_REPO_DIR}" ]] && [[ -f "${LOCAL_REPO_DIR}/veyra-local.db.tar.gz" ]]; then
    printf 'Local repo detected: %s\n' "${LOCAL_REPO_DIR}"
  fi
  if command -v mkarchiso >/dev/null 2>&1; then
    printf 'mkarchiso detected: %s\n' "$(command -v mkarchiso)"
  else
    printf 'mkarchiso not found on PATH (required on Arch Linux build host)\n'
  fi
  exit 0
fi

if [[ "${DRY_RUN}" -eq 1 ]]; then
  printf '[dry-run] rm -rf %q %q\n' "${STAGING_PROFILE}" "${ARCHISO_WORK}"
  printf '[dry-run] mkdir -p %q %q %q %q %q %q\n' \
    "${STAGING_PROFILE}/airootfs/opt/veyra/iso" \
    "${STAGING_PROFILE}/airootfs/usr/local/bin" \
    "${STAGING_PROFILE}/airootfs/etc/systemd/system/multi-user.target.wants" \
    "${ARCHISO_WORK}" \
    "${OUT_DIR}" \
    "${STAGING_PROFILE}/airootfs/opt/veyra/repo"
  printf '[dry-run] cp -a %q/. %q/\n' "${PROFILE_SRC}" "${STAGING_PROFILE}"
  for dir in "${PAYLOAD_DIRS[@]}"; do
    printf '[dry-run] cp -a %q %q\n' "${REPO_ROOT}/${dir}" "${STAGING_PROFILE}/airootfs/opt/veyra/${dir}"
  done
  printf '[dry-run] cp -a %q %q\n' "${SCRIPT_DIR}/live-niri.kdl" "${STAGING_PROFILE}/airootfs/opt/veyra/iso/live-niri.kdl"
  printf '[dry-run] cp -a %q %q\n' "${SCRIPT_DIR}/live-session.sh" "${STAGING_PROFILE}/airootfs/opt/veyra/iso/live-session.sh"
  printf '[dry-run] ln -sfn /usr/share/zoneinfo/UTC %q\n' "${STAGING_PROFILE}/airootfs/etc/localtime"
  printf '[dry-run] ln -sfn /dev/null %q\n' "${STAGING_PROFILE}/airootfs/etc/systemd/system/systemd-firstboot.service"
  printf '[dry-run] ln -sfn /usr/lib/systemd/system/NetworkManager.service %q\n' "${STAGING_PROFILE}/airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service"
  printf '[dry-run] ln -sfn /usr/lib/systemd/system/iwd.service %q\n' "${STAGING_PROFILE}/airootfs/etc/systemd/system/multi-user.target.wants/iwd.service"
  printf '[dry-run] ln -sfn /etc/systemd/system/pacman-init.service %q\n' "${STAGING_PROFILE}/airootfs/etc/systemd/system/multi-user.target.wants/pacman-init.service"
  printf '[dry-run] ln -sfn /opt/veyra/cli/veyra %q\n' "${STAGING_PROFILE}/airootfs/usr/local/bin/veyra"
  printf '[dry-run] ln -sfn /opt/veyra/installer/veyra_install.py %q\n' "${STAGING_PROFILE}/airootfs/usr/local/bin/veyra-install"
  printf '[dry-run] chmod 755 %q %q %q\n' \
    "${STAGING_PROFILE}/airootfs/opt/veyra/cli/veyra" \
    "${STAGING_PROFILE}/airootfs/opt/veyra/installer/veyra_install.py" \
    "${STAGING_PROFILE}/airootfs/opt/veyra/iso/live-session.sh"
  if [[ -n "${LOCAL_REPO_DIR}" ]]; then
    printf '[dry-run] append [veyra-local] (file://%s) to %q\n' "${LOCAL_REPO_DIR}" "${STAGING_PROFILE}/pacman.conf"
    printf '[dry-run] cp -a %q/. %q/\n' "${LOCAL_REPO_DIR}" "${STAGING_PROFILE}/airootfs/opt/veyra/repo"
  fi
  printf '[dry-run] mkarchiso -v -w %q -o %q %q\n' "${ARCHISO_WORK}" "${OUT_DIR}" "${STAGING_PROFILE}"
  exit 0
fi

if ! command -v mkarchiso >/dev/null 2>&1; then
  printf 'Error: mkarchiso is not installed. Install archiso on an Arch Linux host.\n' >&2
  exit 1
fi

if [[ "${EUID}" -ne 0 ]]; then
  printf 'Error: mkarchiso must be run as root.\n' >&2
  exit 1
fi

rm -rf "${STAGING_PROFILE}" "${ARCHISO_WORK}"
mkdir -p \
  "${STAGING_PROFILE}/airootfs/opt/veyra/iso" \
  "${STAGING_PROFILE}/airootfs/usr/local/bin" \
  "${STAGING_PROFILE}/airootfs/etc/systemd/system/multi-user.target.wants" \
  "${ARCHISO_WORK}" \
  "${OUT_DIR}"

cp -a "${PROFILE_SRC}/." "${STAGING_PROFILE}/"

for dir in "${PAYLOAD_DIRS[@]}"; do
  cp -a "${REPO_ROOT}/${dir}" "${STAGING_PROFILE}/airootfs/opt/veyra/${dir}"
done

cp -a "${SCRIPT_DIR}/live-niri.kdl" "${STAGING_PROFILE}/airootfs/opt/veyra/iso/live-niri.kdl"
cp -a "${SCRIPT_DIR}/live-session.sh" "${STAGING_PROFILE}/airootfs/opt/veyra/iso/live-session.sh"

ln -sfn /usr/share/zoneinfo/UTC "${STAGING_PROFILE}/airootfs/etc/localtime"
ln -sfn /dev/null "${STAGING_PROFILE}/airootfs/etc/systemd/system/systemd-firstboot.service"
ln -sfn /usr/lib/systemd/system/NetworkManager.service "${STAGING_PROFILE}/airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service"
ln -sfn /usr/lib/systemd/system/iwd.service "${STAGING_PROFILE}/airootfs/etc/systemd/system/multi-user.target.wants/iwd.service"
ln -sfn /etc/systemd/system/pacman-init.service "${STAGING_PROFILE}/airootfs/etc/systemd/system/multi-user.target.wants/pacman-init.service"

ln -sfn /opt/veyra/cli/veyra "${STAGING_PROFILE}/airootfs/usr/local/bin/veyra"
ln -sfn /opt/veyra/installer/veyra_install.py "${STAGING_PROFILE}/airootfs/usr/local/bin/veyra-install"
chmod 755 \
  "${STAGING_PROFILE}/airootfs/opt/veyra/cli/veyra" \
  "${STAGING_PROFILE}/airootfs/opt/veyra/installer/veyra_install.py" \
  "${STAGING_PROFILE}/airootfs/opt/veyra/iso/live-session.sh"

if [[ -n "${LOCAL_REPO_DIR}" ]]; then
  ABS_LOCAL_REPO="$(cd "${LOCAL_REPO_DIR}" && pwd)"
  if [[ ! -f "${ABS_LOCAL_REPO}/veyra-local.db.tar.gz" ]]; then
    printf 'Error: local repo database missing: %s/veyra-local.db.tar.gz\n' "${ABS_LOCAL_REPO}" >&2
    exit 1
  fi
  cat >> "${STAGING_PROFILE}/pacman.conf" <<EOF

[veyra-local]
SigLevel = Optional TrustAll
Server = file://${ABS_LOCAL_REPO}
EOF
  mkdir -p "${STAGING_PROFILE}/airootfs/opt/veyra/repo"
  cp -a "${ABS_LOCAL_REPO}/." "${STAGING_PROFILE}/airootfs/opt/veyra/repo/"
fi

mkarchiso -v -w "${ARCHISO_WORK}" -o "${OUT_DIR}" "${STAGING_PROFILE}"
