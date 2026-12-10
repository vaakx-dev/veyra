#!/usr/bin/env bash
iso_name="veyra"
iso_label="VEYRA_LIVE"
iso_publisher="Veyra Linux"
iso_application="Veyra Live and Install ISO"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="veyra"
buildmodes=('iso')
bootmodes=(
  'bios.syslinux.mbr'
  'bios.syslinux.eltorito'
  'uefi-x64.systemd-boot.esp'
  'uefi-x64.systemd-boot.eltorito'
)
arch="x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-Xdict-size' '1M')
bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '--long' '-19')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/root"]="0:0:750"
  ["/usr/local/bin/veyra"]="0:0:755"
  ["/usr/local/bin/veyra-install"]="0:0:755"
  ["/opt/veyra/cli/veyra"]="0:0:755"
  ["/opt/veyra/installer/veyra_install.py"]="0:0:755"
)
