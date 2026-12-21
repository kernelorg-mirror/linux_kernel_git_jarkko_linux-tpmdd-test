#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) Opinsys Oy 2026
# Copyright (C) 2026 Jarkko Sakkinen <jarkko@kernel.org>

set -euo pipefail

: "${TARGET_DIR:?}" "${HOST_DIR:?}" "${STAGING_DIR:?}"

# Buildroot applies system presets later, but not user presets.
"${HOST_DIR}/bin/systemctl" --root="${TARGET_DIR}" --global preset-all
rm -f "${TARGET_DIR}/etc/xdg/autostart/pulseaudio.desktop" \
  "${TARGET_DIR}/usr/share/xsessions/gnome.desktop" \
  "${TARGET_DIR}/usr/share/gdm/greeter/autostart/orca-autostart.desktop"

units="${TARGET_DIR}/usr/lib/systemd/user"
for component in Color PrintNotifications Smartcard Wwan; do
  [[ ! -e ${units}/org.gnome.SettingsDaemon.${component}.target ]] || continue
  sed -i "/^Wants=org\\.gnome\\.SettingsDaemon\\.${component}\\.target$/d" \
    "${units}/gnome-session-basic-services.target" \
    "${units}/gnome-session-services.target"
done

for component in MediaKeys Rfkill Sharing; do
  service="${units}/org.gnome.SettingsDaemon.${component}.service"
  [[ -f ${service} ]] || continue
  mkdir -p "${service}.d"
  printf '%s\n' '[Unit]' 'ConditionEnvironment=!XDG_SESSION_CLASS=greeter' \
    > "${service}.d/10-tpmdd-skip-greeter.conf"
done

# GJS also loads Mutter's private types outside GNOME Shell.
for typelib in "${TARGET_DIR}/usr/lib/mutter-18/"*.typelib; do
  test -f "${typelib}"
  ln -sfn "../mutter-18/${typelib##*/}" "${TARGET_DIR}/usr/lib/girepository-1.0/"
done

# Merge the JPEG XL definition and package MIME types into Buildroot's cache.
mime=$(mktemp -d)
trap 'rm -rf -- "${mime}"' EXIT
mkdir "${mime}/packages"
cp "${STAGING_DIR}/usr/share/mime/packages/"*.xml "${mime}/packages/"
cp "${TARGET_DIR}/usr/share/mime/packages/"*.xml "${mime}/packages/"
"${HOST_DIR}/bin/update-mime-database" "${mime}"
install -m644 "${mime}/mime.cache" "${TARGET_DIR}/usr/share/mime/mime.cache"
