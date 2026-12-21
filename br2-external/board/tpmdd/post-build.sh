#!/usr/bin/env bash

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>
# Copyright (C) Opinsys Oy 2026

set -euo pipefail

: "${TARGET_DIR:?TARGET_DIR must be set by Buildroot}"
: "${BINARIES_DIR:?BINARIES_DIR must be set by Buildroot}"
: "${HOST_DIR:?HOST_DIR must be set by Buildroot}"
: "${BR2_EXTERNAL_TPMDD_PATH:?BR2_EXTERNAL_TPMDD_PATH must be set by Buildroot}"
TPMDD_ARCH=${2:?architecture argument required (x64 or arm64)}

modules_dir="${TARGET_DIR}/usr/lib/modules"
kver=$(find "${modules_dir}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -n1)
if [[ -z "${kver}" ]]; then
  echo "No kernel modules found in ${modules_dir}" >&2
  exit 1
fi

case "${TPMDD_ARCH}" in
  x64)
    kernel="${TARGET_DIR}/boot/bzImage"
    target_arch=x86_64
    ldso_name=ld-linux-x86-64.so.2
    ;;
  arm64)
    kernel="${TARGET_DIR}/boot/Image"
    target_arch=aarch64
    ldso_name=ld-linux-aarch64.so.1
    ;;
  *)
    echo "unknown TPMDD_ARCH: ${TPMDD_ARCH}" >&2
    exit 1
    ;;
esac

install -Dm644 "${kernel}" "${modules_dir}/${kver}/vmlinuz"

# bootc container identity
tpmdd_version="${TPMDD_VERSION:?TPMDD_VERSION is required}"
install -d -m 0755 "${TARGET_DIR}/usr/lib" "${TARGET_DIR}/etc"
cat > "${TARGET_DIR}/usr/lib/os-release" <<OSREL
NAME=tpmdd
ID=tpmdd
VARIANT_ID=${TPMDD_VARIANT:?TPMDD_VARIANT is required}
VERSION="${tpmdd_version}"
VERSION_ID=${tpmdd_version}
PRETTY_NAME="linux-tpmdd ${tpmdd_version}"
IMAGE_ID=tpmdd
IMAGE_VERSION=${tpmdd_version}
OSREL
ln -sfn ../usr/lib/os-release "${TARGET_DIR}/etc/os-release"

if [[ -n "${TPMDD_SIGNING_DIR:-}" ]]; then
  install -Dm644 "${TPMDD_SIGNING_DIR}/cosign/"*.pub -t "${TARGET_DIR}/etc/pki/tpmdd/cosign"
  install -Dm644 "${TPMDD_SIGNING_DIR}/policy.json" "${TARGET_DIR}/etc/containers/policy.json"
  install -Dm644 "${TPMDD_SIGNING_DIR}/registries.yaml" \
    "${TARGET_DIR}/etc/containers/registries.d/tpmdd.yaml"
fi

if [ -f "${TARGET_DIR}/etc/sudoers.d/tpmdd" ]; then
  chmod 0440 "${TARGET_DIR}/etc/sudoers.d/tpmdd"
fi

install -Dm755 "${BR2_EXTERNAL_TPMDD_PATH}/board/tpmdd/dracut-util" \
  "${TARGET_DIR}/usr/lib/dracut/dracut-util"
install -Dm644 "${BR2_EXTERNAL_TPMDD_PATH}/board/tpmdd/dracut.conf" \
  "${TARGET_DIR}/etc/dracut.conf.d/30-tpmdd.conf"

# bootc/composefs rootfs layout: mutable paths live under /var.
for d in boot efi home root usr/local srv opt mnt var; do
  rm -rf "${TARGET_DIR:?}/${d}"
done

mkdir -p \
  "${TARGET_DIR}/sysroot" \
  "${TARGET_DIR}/boot" \
  "${TARGET_DIR}/var" \
  "${TARGET_DIR}/var/tmp" \
  "${TARGET_DIR}/var/roothome" \
  "${TARGET_DIR}/var/home" \
  "${TARGET_DIR}/var/srv" \
  "${TARGET_DIR}/var/opt" \
  "${TARGET_DIR}/var/mnt" \
  "${TARGET_DIR}/var/usrlocal" \
  "${TARGET_DIR}/usr/lib/tmpfiles.d"
{
  for dir in opt home srv mnt usrlocal; do
    echo "d /var/${dir} 0755 root root -"
  done
  echo "d /var/roothome 0700 root root -"
  echo "d /run/media 0755 root root -"
} > "${TARGET_DIR}/usr/lib/tmpfiles.d/bootc-base-dirs.conf"

# Drop systemd tmpfiles that assume /home, /srv, /root are real directories.
if [ -f "${TARGET_DIR}/usr/lib/tmpfiles.d/home.conf" ]; then
  sed -i -E '/^[Qq][[:space:]]+\/(home|srv)\b/d' \
    "${TARGET_DIR}/usr/lib/tmpfiles.d/home.conf"
fi
if [ -f "${TARGET_DIR}/usr/lib/tmpfiles.d/provision.conf" ]; then
  sed -i -E '/^d-?[[:space:]]+\/root[[:space:]]+:?0[0-9]{3}/d' \
    "${TARGET_DIR}/usr/lib/tmpfiles.d/provision.conf"
fi

# dracut-install prefixes absolute module paths with the sysroot. Bridge only
# host lib/dracut so target binaries still win path lookup.
host_dracut_link="${TARGET_DIR}${HOST_DIR}/lib/dracut"
mkdir -p "$(dirname "${host_dracut_link}")"
ln -sfn "${HOST_DIR}/lib/dracut" "${host_dracut_link}"
cleanup_host_dracut_link() {
  rm -f "${host_dracut_link}"
  rmdir -p "$(dirname "${host_dracut_link}")" 2>/dev/null || true
}
trap cleanup_host_dracut_link EXIT

"${HOST_DIR}/bin/dracut" --sysroot "${TARGET_DIR}" \
  --tmpdir "${BINARIES_DIR}" \
  --force "${TARGET_DIR}/usr/lib/modules/${kver}/initramfs.img" "${kver}"

cleanup_host_dracut_link
trap - EXIT

ln -sfT var/roothome "${TARGET_DIR}/root"
ln -sfT var/srv "${TARGET_DIR}/srv"
ln -sfT var/opt "${TARGET_DIR}/opt"
ln -sfT var/mnt "${TARGET_DIR}/mnt"
ln -sfT var/home "${TARGET_DIR}/home"
ln -sfT ../var/usrlocal "${TARGET_DIR}/usr/local"

ln -sfn /dev/null "${TARGET_DIR}/etc/systemd/system/bootc-fetch-apply-updates.timer"

find "${TARGET_DIR}/etc/systemd/system" -type l -regextype posix-extended \
  -regex '.*/Cu[[:alnum:]]{6}' -delete

if [[ ${TPMDD_VARIANT} == gnome ]]; then
  bash "${BR2_EXTERNAL_TPMDD_PATH}/board/tpmdd/gnome.sh"
else
  getty_wants="${TARGET_DIR}/etc/systemd/system/getty.target.wants"
  mkdir -p "${getty_wants}"
  for tty in tty{1..6}; do
    ln -sfn /usr/lib/systemd/system/getty@.service "${getty_wants}/getty@${tty}.service"
  done
fi

bootc_bin="${TARGET_DIR}/usr/bin/bootc"
bootc_ldso="${TARGET_DIR}/lib/${ldso_name}"
bootc_libpath="${TARGET_DIR}/lib:${TARGET_DIR}/usr/lib"
if [[ ! -x "${bootc_bin}" ]]; then
  echo "warning: skipping bootc container lint: ${bootc_bin} missing" >&2
elif [[ "$(uname -m)" == "${target_arch}" && -x "${bootc_ldso}" ]]; then
  "${bootc_ldso}" --library-path "${bootc_libpath}" "${bootc_bin}" \
    container lint --rootfs "${TARGET_DIR}" --skip baseimage-root --skip baseimage-composefs
else
  echo "warning: skipping bootc container lint: cannot run target bootc on host" >&2
fi
