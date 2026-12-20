#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) Opinsys Oy 2026

set -euo pipefail

case "${1:-}" in
  configure|build)
    command=$1
    ;;
  *)
    echo "usage: $0 <configure|build>" >&2
    exit 1
    ;;
esac
if (($# != 1)); then
  echo "usage: $0 <configure|build>" >&2
  exit 1
fi

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
export -n TPMDD_COSIGN_KEY_CMD
if [[ "${command}" == build ]]; then
  . scripts/cosign.sh
fi

: "${BOARD:?BOARD is required}"
: "${BOARD_DIR:?BOARD_DIR is required}"
: "${TPMDD_ARCH:?TPMDD_ARCH is required}"
: "${TPMDD_VERSION:?TPMDD_VERSION is required}"
: "${TPMDD_OVERLAY_DIR:?TPMDD_OVERLAY_DIR is required}"
: "${BUILDROOT_JOBS:?BUILDROOT_JOBS is required}"
: "${BUILDROOT_SRC_DIR:?BUILDROOT_SRC_DIR is required}"
: "${BUILDROOT_DL_DIR:?BUILDROOT_DL_DIR is required}"
: "${BUILDROOT_TARBALL:?BUILDROOT_TARBALL is required}"
: "${BUILDROOT_HASH:?BUILDROOT_HASH is required}"
: "${BUILDROOT_PATCH:?BUILDROOT_PATCH is required}"
: "${BUILDROOT_PATCH_STAMP:?BUILDROOT_PATCH_STAMP is required}"
: "${BUILDROOT_PATCH_LOCK:?BUILDROOT_PATCH_LOCK is required}"
: "${SDK_INSTALL_DIR:?SDK_INSTALL_DIR is required}"
SDK_INSTALL_STAMP="${SDK_INSTALL_DIR}/.archive-sha256"
: "${CCACHE_DIR:?CCACHE_DIR is required}"
: "${SOURCE_DATE_EPOCH:?SOURCE_DATE_EPOCH is required}"

[[ "${FORCE:-0}" == 0 || "${FORCE:-0}" == 1 ]] || {
  echo 'FORCE must be 0 or 1' >&2
  exit 1
}
wayland=${WAYLAND:-0}
[[ "${wayland}" == 0 || "${wayland}" == 1 ]] || {
  echo 'WAYLAND must be 0 or 1' >&2
  exit 1
}

mkdir -p "$(dirname "${BUILDROOT_PATCH_LOCK}")"
exec 9>"${BUILDROOT_PATCH_LOCK%.patch}.build"
flock 9

./scripts/buildroot-setup.sh "${BUILDROOT_PATCH_LOCK}" "${BUILDROOT_TARBALL}" \
  "${BUILDROOT_HASH}" "${BOARD_DIR}" "${BUILDROOT_SRC_DIR}" \
  "${BUILDROOT_PATCH_STAMP}" "${BUILDROOT_PATCH}"

state=(python3 "${PWD}/scripts/state.py")
state_dir="${BOARD_DIR}/stamp/orchestration"
mkdir -p "${state_dir}"

make_args=(
  -j"${BUILDROOT_JOBS}" -C "${BUILDROOT_SRC_DIR}"
  O="${BOARD_DIR}" BR2_EXTERNAL="${PWD}/br2-external" BR2_CCACHE_DIR="${CCACHE_DIR}"
  BR2_DL_DIR="${BUILDROOT_DL_DIR}" SDK_INSTALL_DIR="${SDK_INSTALL_DIR}"
  SDK_ARCHIVE_SHA256="$(<"${SDK_INSTALL_STAMP}")"
  TPMDD_VERSION="${TPMDD_VERSION}" TPMDD_OVERLAY_DIR="${TPMDD_OVERLAY_DIR}"
  TPMDD_LINUX_DIR="${PWD}/linux"
  SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}"
  BR2_CCACHE=y
)

configure_args=(
  key
  --path "configs/${BOARD}_defconfig"
  --path br2-external/Config.in
  --path br2-external/external.desc
  --path "${BUILDROOT_PATCH_STAMP}"
  --path "${SDK_INSTALL_STAMP}"
  --path scripts/buildroot-board.sh
  --value "source=${BUILDROOT_SRC_DIR}"
  --value "sdk=${SDK_INSTALL_DIR}"
  --value "board=${BOARD_DIR}"
  --value "epoch=${SOURCE_DATE_EPOCH}"
  --value "wayland=${wayland}"
)
shopt -s globstar nullglob
for path in br2-external/package/**/Config.in; do
  [[ -f "$path" || -L "$path" ]] && configure_args+=(--path "$path")
done
shopt -u globstar nullglob

# A stale key is a cache miss. An I/O or command error must stop the build.
state_matches() {
  local status=0
  "${state[@]}" check "$@" || status=$?
  if ((status > 1)); then
    exit "${status}"
  fi
  return "${status}"
}

configure_key=$("${state[@]}" "${configure_args[@]}")
if [[ "${command}" == configure ]] || ! state_matches "${state_dir}/configure.json" \
    --key "${configure_key}" --path "${BOARD_DIR}/.config"; then
  echo "${BOARD}: applying configuration"
  rm -f "${state_dir}/build.json"
  defconfig="${PWD}/configs/${BOARD}_defconfig"
  if [[ "${wayland}" == 1 ]]; then
    (
      merged=$(mktemp "${state_dir}/wayland_defconfig.XXXXXX")
      trap 'rm -f -- "${merged}"' EXIT
      {
        cat "${defconfig}"
        printf '\nBR2_PACKAGE_WAYLAND=y\n'
      } > "${merged}"
      mv -fT -- "${merged}" "${state_dir}/wayland_defconfig"
    )
    defconfig="${state_dir}/wayland_defconfig"
  fi
  make "${make_args[@]}" defconfig BR2_DEFCONFIG="${defconfig}"
  if [[ "${wayland}" == 1 ]] && ! grep -qx 'BR2_PACKAGE_WAYLAND=y' "${BOARD_DIR}/.config"; then
    echo "${BOARD}: WAYLAND=1 did not enable BR2_PACKAGE_WAYLAND" >&2
    exit 1
  fi
  "${state[@]}" save "${state_dir}/configure.json" --key "${configure_key}" --path "${BOARD_DIR}/.config"
fi

[[ "${command}" == build ]] || exit 0

export TARGET_DIR="${BOARD_DIR}/target" BR2_EXTERNAL_TPMDD_PATH="${PWD}/br2-external"
: "${TPMDD_TARGET_IMGREF:?TPMDD_TARGET_IMGREF is required}"
packages=(python3 "${PWD}/scripts/package-state.py")
prepare_packages() {
  "${packages[@]}" prepare --root "${PWD}" --board "${BOARD_DIR}" \
    --source "${BUILDROOT_SRC_DIR}" -- "${make_args[@]}"
}

signing_dir=
private_keys=()
public_keys=()
if [[ -n "${secrets_dir}" ]]; then
  # Use Buildroot's Go and the same vendored Sigstore library as Skopeo.
  prepare_packages
  make "${make_args[@]}" host-skopeo
  skopeo_dir=$(make "${make_args[@]}" -s --no-print-directory printvars VARS=HOST_SKOPEO_DIR)
  GOPROXY=off GOTOOLCHAIN=local "${BOARD_DIR}/per-package/host-skopeo/host/bin/go" \
    run -C "${skopeo_dir#HOST_SKOPEO_DIR=}" -mod=vendor "${PWD}/scripts/cosign-keys.go" "${secrets_dir}"
  private_keys=("${secrets_dir}"/key-*.private)
  public_keys=("${secrets_dir}"/key-*.pub)
  signing_dir="${secrets_dir}/policy"
  mkdir "${signing_dir}"
  python3 scripts/image-policy.py "${signing_dir}" "${TPMDD_TARGET_IMGREF}" "${public_keys[@]}"
fi

input_args=(
  key
  --exclude __pycache__
  --exclude '*.pyc'
  --path Makefile
  --path br2-external
  --path configs
  --path linux
  --path "${TPMDD_OVERLAY_DIR}"
  --path "${SDK_INSTALL_STAMP}"
  --path scripts
  --path buildroot.patch
  --value "source=${BUILDROOT_SRC_DIR}"
  --value "sdk=${SDK_INSTALL_DIR}"
  --value "board=${BOARD_DIR}"
  --value "epoch=${SOURCE_DATE_EPOCH}"
)
if [[ -n "${signing_dir}" ]]; then
  key_id=$(cd "${signing_dir}" && "${state[@]}" key --path cosign)
  input_args+=(--value "cosign=${key_id}")
fi
has_overrides=false
if [[ -e "${BOARD_DIR}/local.mk" ]]; then
  has_overrides=true
fi
env_names=$(compgen -e | LC_ALL=C sort)
while IFS= read -r name; do
  [[ "$name" =~ ^(TPMDD_|BR2_|[A-Za-z0-9_]+_OVERRIDE_SRCDIR$) ]] || continue
  case "${name}" in
    TPMDD_COSIGN_*|*PASSWORD*|*TOKEN*|*SECRET*) continue ;;
    *_OVERRIDE_SRCDIR) has_overrides=true ;;
  esac
  input_args+=(--value "${name}=${!name}")
done <<< "$env_names"

input_key=$("${state[@]}" "${input_args[@]}")
configuration_key=$("${state[@]}" key --path "${BOARD_DIR}/.config")
. scripts/image-lib.sh

outputs=(
  --metadata-path "${BOARD_DIR}/images/${BOARD}.${TPMDD_MEDIA_EXT}"
  --metadata-path "${BOARD_DIR}/images/rootfs.squashfs"
  --metadata-path "${BOARD_DIR}/images/rootfs-live.squashfs"
  --metadata-path "${BOARD_DIR}/images/image.tar"
  --path "${BOARD_DIR}/images/image.manifest"
  --path "${BOARD_DIR}/images/ssh_config"
  --path "${BOARD_DIR}/images/live-ssh/id-rsa"
  --path "${BOARD_DIR}/images/live-ssh/id-rsa.pub"
)
if [[ -n "${signing_dir}" ]]; then
  outputs+=(--path "${BOARD_DIR}/images/cosign" --metadata-path "${BOARD_DIR}/images/image.signed")
else
  for path in "${BOARD_DIR}/images/"{cosign,image.signed}; do
    if [[ -e "${path}" || -L "${path}" ]]; then
      FORCE=1
    fi
  done
fi

update_build_key() {
  local build_tree
  build_tree=$("${state[@]}" build-tree "${BOARD_DIR}")
  build_key=$("${state[@]}" key \
    --value "inputs=${input_key}" \
    --value "packages=${build_tree}" \
    --path "${BOARD_DIR}/.config" \
    --path "${state_dir}/packages.json")
}

exit_if_current() {
  if [[ "${FORCE:-0}" == 1 || ! -f "${state_dir}/packages.json" ||
        -e "${state_dir}/packages.pending.json" ]]; then
    return 0
  fi
  update_build_key
  if state_matches "${state_dir}/build.json" --key "${build_key}" "${outputs[@]}"; then
    rm -f "${state_dir}/packages.next.json"
    echo "${BOARD}: up to date"
    exit 0
  fi
}

# Source overrides need a fresh package snapshot before checking the build key.
if [[ "${has_overrides}" == false ]]; then
  exit_if_current
fi

if [[ -z "${signing_dir}" ]]; then
  prepare_packages
fi

if [[ "${has_overrides}" == true ]]; then
  exit_if_current
fi

if [[ "${FORCE:-0}" == 1 ]]; then
  echo "${BOARD}: forced build"
else
  echo "${BOARD}: inputs, package state or outputs changed; running incremental build"
fi

rm -f "${state_dir}/build.json"
"${packages[@]}" assemble --board "${BOARD_DIR}"

TPMDD_SIGNING_DIR="${signing_dir}" make "${make_args[@]}"

export BINARIES_DIR="${BOARD_DIR}/images" HOST_DIR="${BOARD_DIR}/host"
goarch=$(make "${make_args[@]}" -s --no-print-directory printvars VARS=GO_GOARCH)
TPMDD_SIGNING_DIR="${signing_dir}" \
  ./scripts/image-manifest.sh "${BINARIES_DIR}/rootfs-oci-latest-${goarch#GO_GOARCH=}-linux.oci-image.tar" \
    "${private_keys[@]}"
./scripts/image-live-rootfs.sh
./scripts/image-live-media.sh

for i in "${!public_keys[@]}"; do
  cmp -- "${public_keys[i]}" "${signing_dir}/cosign/key-${i}.pub"
done
current_input_key=$("${state[@]}" "${input_args[@]}")
current_configuration_key=$("${state[@]}" key --path "${BOARD_DIR}/.config")
if [[ "${input_key}" != "${current_input_key}" || "${configuration_key}" != "${current_configuration_key}" ]]; then
  echo "${BOARD}: inputs changed during the build; not recording an up-to-date result" >&2
  exit 1
fi

"${packages[@]}" commit --root "${PWD}" --board "${BOARD_DIR}" \
  --source "${BUILDROOT_SRC_DIR}" -- "${make_args[@]}"
update_build_key
"${state[@]}" save "${state_dir}/configure.json" --key "${configure_key}" --path "${BOARD_DIR}/.config"
"${state[@]}" save "${state_dir}/build.json" --key "${build_key}" "${outputs[@]}"
