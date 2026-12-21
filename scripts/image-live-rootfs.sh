#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>
# Copyright (C) Opinsys Oy 2026

set -euo pipefail

if [[ "${1:-}" == --pack ]]; then
  shift
  rootfs=$1
  stage=$2
  output=$3
  digest=$4
  installer_config=$5
  live_ssh=$6
  source_date_epoch=$7

  unsquashfs -quiet -d "${stage}" "${rootfs}"
  sed -i 's/^root:[^:]*:/root:!:/' "${stage}/etc/shadow"
  sed -i '1iPermitRootLogin no\nAuthenticationMethods publickey' "${stage}/etc/ssh/sshd_config"
  "${BUILDROOT_SRC_DIR}/support/scripts/mkusers" \
    "${BR2_EXTERNAL_TPMDD_PATH}/board/tpmdd/live-users.txt" "${stage}" >/dev/null
  ids=$(awk -F: '$1 == "tpmdd" { print $3 ":" $4 }' "${stage}/etc/passwd")
  if [[ ! ${ids} =~ ^([1-9][0-9]*):([1-9][0-9]*)$ ]]; then
    echo 'Expected one non-root tpmdd account in the live rootfs' >&2
    exit 1
  fi
  uid=${BASH_REMATCH[1]}
  gid=${BASH_REMATCH[2]}
  home="${stage}/var/home/tpmdd"
  install -d -m 0700 -o "${uid}" -g "${gid}" "${home}" "${home}/.ssh"
  install -m 0600 -o "${uid}" -g "${gid}" \
    "${live_ssh}/id-rsa.pub" "${home}/.ssh/authorized_keys"
  install -d "${stage}/usr/share/tpmdd"
  sed "s/@OCI_DIGEST@/${digest}/" "${installer_config}" \
    > "${stage}/usr/share/tpmdd/installer.yaml"
  if [[ ${TPMDD_VARIANT} == gnome ]]; then
    live="${BR2_EXTERNAL_TPMDD_PATH}/board/tpmdd/gnome-live"
    install -Dm644 "${live}/gdm-autologin" "${stage}/etc/pam.d/gdm-autologin"
    install -Dm644 "${live}/gdm-custom.conf" "${stage}/etc/gdm/custom.conf"
    install -Dm600 "${live}/tpmdd" "${stage}/var/lib/AccountsService/users/tpmdd"
    # The passwordless live user cannot unlock a locked GNOME session.
    dconf_dir="${stage}/etc/dconf"
    install -d "${dconf_dir}/"{profile,db}
    printf '%s\n' user-db:user system-db:local > "${dconf_dir}/profile/user"
    "${HOST_DIR}/bin/dconf" compile "${dconf_dir}/db/local" "${live}/dconf"

    work=$8
    flatpak_dir="${stage}/var/lib/flatpak"
    mv -T -- "${work}/flatpak" "${flatpak_dir}"
    chown -hR 0:0 "${flatpak_dir}"
    cat >> "${stage}/usr/share/tpmdd/installer.yaml" <<'YAML'

seeds:
  - name: flatpak
    target: /var/lib/flatpak
    liveStore: /var/lib/flatpak
YAML
  fi
  environment="${stage}/etc/environment"
  if [[ ! -e ${environment} ]] || ! grep -q '^PUU_INSTALL_CONFIG=' "${environment}"; then
    printf 'PUU_INSTALL_CONFIG=/usr/share/tpmdd/installer.yaml\n' >> "${environment}"
  fi
  pam_config="${stage}/etc/pam.d/system-auth"
  test -f "${pam_config}"
  grep -q pam_env.so "${pam_config}" ||
    printf 'session  required pam_env.so\n' >> "${pam_config}"
  install -d -m 0755 "${stage}/etc/sudoers.d"
  sudoers="${stage}/etc/sudoers.d/tpmdd-live"
  printf '%s\n' 'Defaults env_file=/etc/environment' \
    'tpmdd ALL=(ALL:ALL) NOPASSWD: ALL' > "${sudoers}"
  chmod 0440 "${sudoers}"
  chown 0:0 "${sudoers}"
  chown -R 0:0 "${stage}/usr/share/tpmdd"
  touch -d "@${source_date_epoch}" \
    "${stage}/usr/share/tpmdd" "${stage}/usr/share/tpmdd/installer.yaml" \
    "${stage}/etc/"{passwd,shadow,group} "${stage}/etc/ssh/sshd_config" \
    "${stage}/etc/environment" "${stage}/etc/pam.d/system-auth" "${sudoers}"
  SOURCE_DATE_EPOCH="${source_date_epoch}" mksquashfs "${stage}" "${output}" -noappend -comp gzip
  exit 0
fi

: "${TARGET_DIR:?TARGET_DIR must be set by Buildroot}"
: "${BINARIES_DIR:?BINARIES_DIR must be set by Buildroot}"
: "${HOST_DIR:?HOST_DIR must be set by Buildroot}"
: "${BR2_EXTERNAL_TPMDD_PATH:?BR2_EXTERNAL_TPMDD_PATH must be set by Buildroot}"
: "${TPMDD_ARCH:?TPMDD_ARCH must be set (x64 or arm64)}"
: "${BOARD_DIR:?BOARD_DIR must be set by the build script}"
: "${BUILDROOT_SRC_DIR:?BUILDROOT_SRC_DIR must be set by the build script}"
: "${SOURCE_DATE_EPOCH:?SOURCE_DATE_EPOCH must be set by Buildroot}"
oci_digest="${TPMDD_OCI_DIGEST:?OCI digest is required}"
export SOURCE_DATE_EPOCH TZ=UTC
export PATH="${HOST_DIR}/bin:${HOST_DIR}/sbin:${PATH}"

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
. scripts/image-lib.sh

live_ssh="${BINARIES_DIR}/live-ssh"
install -d -m 0700 "${live_ssh}"
if [[ ! -f "${live_ssh}/id-rsa" ]]; then
  ssh-keygen -C 'tpmdd@linux-tpmdd' -t rsa -f "${live_ssh}/id-rsa" -N ''
fi

rootfs="${BINARIES_DIR}/rootfs.squashfs"
output="${BINARIES_DIR}/rootfs-live.squashfs"
installer_config="${BR2_EXTERNAL_TPMDD_PATH}/board/tpmdd/installer.yaml"

work=$(mktemp -d "${BINARIES_DIR}/rootfs-live.XXXXXX")
trap 'rm -rf -- "${work}"' EXIT
trap 'exit 1' HUP INT TERM

if [[ ${TPMDD_VARIANT} == gnome ]]; then
  DEST_DIR="${work}" ./scripts/flatpak-seed.sh
fi

BR2_CONFIG="${BOARD_DIR}/.config" "${HOST_DIR}/bin/fakeroot" -- "${PWD}/scripts/image-live-rootfs.sh" --pack \
  "${rootfs}" "${work}/root" "${work}/rootfs.squashfs" "${oci_digest}" \
  "${installer_config}" "${live_ssh}" "${SOURCE_DATE_EPOCH}" "${work}"

test -s "${work}/rootfs.squashfs"
mv -fT "${work}/rootfs.squashfs" "${output}"
