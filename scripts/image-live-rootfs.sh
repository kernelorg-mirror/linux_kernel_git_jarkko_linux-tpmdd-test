#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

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
  IFS=: read -r uid gid < <(awk -F: '$1 == "jarkko" { print $3 ":" $4 }' "${stage}/etc/passwd")
  home="${stage}/var/home/jarkko"
  install -d -m 0700 -o "${uid}" -g "${gid}" "${home}" "${home}/.ssh"
  install -m 0600 -o "${uid}" -g "${gid}" \
    "${live_ssh}/id-rsa.pub" "${home}/.ssh/authorized_keys"
  install -d "${stage}/usr/share/tpmdd"
  sed "s/@OCI_DIGEST@/${digest}/" "${installer_config}" \
    > "${stage}/usr/share/tpmdd/installer.yaml"
  grep -q '^PUU_INSTALL_CONFIG=' "${stage}/etc/environment" 2>/dev/null ||
    printf 'PUU_INSTALL_CONFIG=/usr/share/tpmdd/installer.yaml\n' \
      >> "${stage}/etc/environment"
  pam_config="${stage}/etc/pam.d/system-auth"
  test -f "${pam_config}"
  grep -q pam_env.so "${pam_config}" ||
    printf 'session  required pam_env.so\n' >> "${pam_config}"
  install -d -m 0755 "${stage}/etc/sudoers.d"
  sudoers="${stage}/etc/sudoers.d/tpmdd-live"
  printf '%s\n' 'Defaults env_file=/etc/environment' \
    'jarkko ALL=(ALL:ALL) NOPASSWD: ALL' > "${sudoers}"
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
: "${TPMDD_ARCH:?TPMDD_ARCH must be set (amd64 or arm64)}"
: "${BOARD_DIR:?BOARD_DIR must be set by the build script}"
: "${BUILDROOT_SRC_DIR:?BUILDROOT_SRC_DIR must be set by the build script}"
: "${SOURCE_DATE_EPOCH:?SOURCE_DATE_EPOCH must be set by Buildroot}"
export SOURCE_DATE_EPOCH TZ=UTC
export PATH="${HOST_DIR}/bin:${HOST_DIR}/sbin:${PATH}"

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
. scripts/image-lib.sh

live_ssh="${BINARIES_DIR}/live-ssh"
install -d -m 0700 "${live_ssh}"
if [[ ! -f "${live_ssh}/id-rsa" ]]; then
  ssh-keygen -C 'jarkko@linux-tpmdd' -t rsa -f "${live_ssh}/id-rsa" -N ''
fi

state_helper="${PWD}/scripts/state.py"
rootfs="${BINARIES_DIR}/rootfs.squashfs"
oci_source="${BINARIES_DIR}/image.tar"
output="${BINARIES_DIR}/rootfs-live.squashfs"
installer_config="${BR2_EXTERNAL_TPMDD_PATH}/board/tpmdd/installer.yaml"
oci_digest=$(python3 "${state_helper}" oci-digest "${oci_source}")

work=$(mktemp -d "${BINARIES_DIR}/rootfs-live.XXXXXX")
trap 'rm -rf -- "${work}"' EXIT
trap 'exit 1' HUP INT TERM

BR2_CONFIG="${BOARD_DIR}/.config" "${HOST_DIR}/bin/fakeroot" -- "${PWD}/scripts/image-live-rootfs.sh" --pack \
  "${rootfs}" "${work}/root" "${work}/rootfs.squashfs" "${oci_digest}" \
  "${installer_config}" "${live_ssh}" "${SOURCE_DATE_EPOCH}"

test -s "${work}/rootfs.squashfs"
mv -fT "${work}/rootfs.squashfs" "${output}"
