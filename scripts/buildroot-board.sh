#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) Opinsys Oy 2026
# Copyright (C) 2026 Jarkko Sakkinen <jarkko@kernel.org>

set -euo pipefail

if (($# != 1)) || [[ $1 != configure && $1 != build ]]; then
  echo "usage: $0 <configure|build>" >&2
  exit 1
fi
command=$1

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
export -n TPMDD_COSIGN_KEY_CMD TPMDD_PASSWORD_CMD

board=${TPMDD_BOARD:?TPMDD_BOARD is required}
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
sdk_digest=$(<"${SDK_INSTALL_STAMP}")
if [[ ! ${sdk_digest} =~ ^[0-9a-f]{64}$ ]]; then
  echo "Invalid SDK digest in ${SDK_INSTALL_STAMP}" >&2
  exit 1
fi

force=${TPMDD_FORCE:-0}
[[ "${force}" == 0 || "${force}" == 1 ]] || {
  echo 'TPMDD_FORCE must be 0 or 1' >&2
  exit 1
}
base_defconfig="${PWD}/configs/${board}_defconfig"
config_inputs=(--path "${base_defconfig}")
fragment=
overlays=${TPMDD_OVERLAY_DIR}
if [[ "${TPMDD_VARIANT}" == gnome ]]; then
  fragment="${PWD}/configs/gnome.fragment"
  config_inputs+=(--path "${fragment}")
  overlays+=" ${PWD}/br2-external/board/tpmdd/gnome-overlay"
fi

mkdir -p "$(dirname "${BUILDROOT_PATCH_LOCK}")"
exec 9>"${BUILDROOT_PATCH_LOCK%.patch}.build"
flock 9

linux_repo=$(sed -n 's/^BR2_LINUX_KERNEL_CUSTOM_REPO_URL="\([^"]*\)"$/\1/p' "${base_defconfig}")
linux_branch=$(sed -n 's/^BR2_LINUX_KERNEL_CUSTOM_REPO_VERSION="\([^"]*\)"$/\1/p' "${base_defconfig}")
if ! linux_ref=$(git ls-remote --exit-code --branches "${linux_repo}" "refs/heads/${linux_branch}"); then
  echo "${board}: cannot resolve ${linux_repo} ${linux_branch}" >&2
  exit 1
fi
linux_revision=${linux_ref%%$'\t'*}
if [[ ! ${linux_revision} =~ ^[0-9a-f]{40}$ ]]; then
  echo "${board}: invalid commit for ${linux_repo} ${linux_branch}" >&2
  exit 1
fi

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
  SDK_ARCHIVE_SHA256="${sdk_digest}"
  TPMDD_VERSION="${TPMDD_VERSION}" TPMDD_OVERLAY_DIR="${overlays}"
  TPMDD_LINUX_DIR="${PWD}/linux"
  SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}"
  BR2_CCACHE=y
)

configure_args=(
  key
  "${config_inputs[@]}"
  --path br2-external/Config.in
  --path br2-external/external.desc
  --path "${BUILDROOT_PATCH_STAMP}"
  --path "${SDK_INSTALL_STAMP}"
  --path scripts/buildroot-board.sh
  --value "source=${BUILDROOT_SRC_DIR}"
  --value "sdk=${SDK_INSTALL_DIR}"
  --value "board=${BOARD_DIR}"
  --value "epoch=${SOURCE_DATE_EPOCH}"
  --value "linux=${linux_revision}"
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
  echo "${board}: applying configuration"
  rm -f "${state_dir}/build.json"
  defconfig="${state_dir}/resolved_defconfig"
  (
    resolved=$(mktemp "${defconfig}.XXXXXX")
    trap 'rm -f -- "${resolved}"' EXIT
    sed "s/^BR2_LINUX_KERNEL_CUSTOM_REPO_VERSION=.*/BR2_LINUX_KERNEL_CUSTOM_REPO_VERSION=\"${linux_revision}\"/" \
      "${base_defconfig}" > "${resolved}"
    if [[ -n "${fragment}" ]]; then
      cat "${fragment}" >> "${resolved}"
    fi
    mv -fT -- "${resolved}" "${defconfig}"
  )
  make "${make_args[@]}" defconfig BR2_DEFCONFIG="${defconfig}"
  if [[ -n "${fragment}" ]]; then
    while IFS= read -r option; do
      [[ "${option}" == BR2_*=* ]] || continue
      if ! grep -Fxq -- "${option}" "${BOARD_DIR}/.config"; then
        echo "${board}: GNOME requires ${option}" >&2
        exit 1
      fi
    done < "${fragment}"
  fi
  "${state[@]}" save "${state_dir}/configure.json" --key "${configure_key}" --path "${BOARD_DIR}/.config"
fi

[[ "${command}" == build ]] || exit 0

export TARGET_DIR="${BOARD_DIR}/target" BR2_EXTERNAL_TPMDD_PATH="${PWD}/br2-external"
: "${TPMDD_TARGET_IMGREF:?TPMDD_TARGET_IMGREF is required}"
if [[ "${TPMDD_VARIANT}" == gnome ]]; then
  TPMDD_FLATPAK_KEY=$(./scripts/flatpak-seed.sh --key)
  export TPMDD_FLATPAK_KEY
fi
packages=(python3 "${PWD}/scripts/package-state.py")
prepare_packages() {
  local metadata
  metadata=$("${packages[@]}" prepare --root "${PWD}" --board "${BOARD_DIR}" \
    --source "${BUILDROOT_SRC_DIR}" -- "${make_args[@]}")
  IFS=$'\t' read -r goarch skopeo_dir <<< "${metadata}"
}

. scripts/cosign.sh
signing_dir=
private_keys=()
public_keys=()
if [[ -n "${secrets_dir}" ]]; then
  # Use Buildroot's Go and the same vendored Sigstore library as Skopeo.
  prepare_packages
  make "${make_args[@]}" host-skopeo
  GOPROXY=off GOTOOLCHAIN=local "${BOARD_DIR}/per-package/host-skopeo/host/bin/go" \
    run -C "${skopeo_dir}" -mod=vendor "${PWD}/scripts/cosign-keys.go" "${secrets_dir}"
  rm -- "${secrets_dir}/keys"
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
  "${config_inputs[@]}"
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
    TPMDD_FORCE|TPMDD_CONTAINER*|TPMDD_DEVICE) continue ;;
    TPMDD_COSIGN_*|*PASSWORD*|*TOKEN*|*SECRET*) continue ;;
    *_OVERRIDE_SRCDIR) has_overrides=true ;;
  esac
  input_args+=(--value "${name}=${!name}")
done <<< "$env_names"

input_key=$("${state[@]}" "${input_args[@]}")
configuration_key=$("${state[@]}" key --path "${BOARD_DIR}/.config")
. scripts/image-lib.sh

outputs=(
  --metadata-path "${BOARD_DIR}/images/${board}.${TPMDD_MEDIA_EXT}"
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
      force=1
    fi
  done
fi

build_key_cmd=("${state[@]}" build-key "${BOARD_DIR}" "${input_key}")

exit_if_current() {
  if [[ "${force}" == 1 || ! -f "${state_dir}/packages.json" ||
        -e "${state_dir}/packages.pending.json" ]]; then
    return 0
  fi
  build_key=$("${build_key_cmd[@]}")
  if state_matches "${state_dir}/build.json" --key "${build_key}" "${outputs[@]}"; then
    rm -f "${state_dir}/packages.next.json"
    echo "${board}: up to date"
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

if [[ "${force}" == 1 ]]; then
  echo "${board}: forced build"
else
  echo "${board}: inputs, package state or outputs changed; running incremental build"
fi

rm -f "${state_dir}/build.json"
"${packages[@]}" assemble --board "${BOARD_DIR}"

TPMDD_SIGNING_DIR="${signing_dir}" make "${make_args[@]}"

export BINARIES_DIR="${BOARD_DIR}/images" HOST_DIR="${BOARD_DIR}/host"
oci_source="${BINARIES_DIR}/rootfs-oci-latest-${goarch}-linux.oci-image.tar"
oci_digest=$("${state[@]}" oci-digest "${oci_source}")
TPMDD_OCI_DIGEST="${oci_digest}" TPMDD_SIGNING_DIR="${signing_dir}" \
  ./scripts/image-manifest.sh "${oci_source}" "${private_keys[@]}"
if [[ -n "${secrets_dir}" ]]; then
  rm -- "${secrets_dir}/passphrase" "${private_keys[@]}"
fi
TPMDD_OCI_DIGEST="${oci_digest}" ./scripts/image-live-rootfs.sh
./scripts/image-live-media.sh

for i in "${!public_keys[@]}"; do
  cmp -- "${public_keys[i]}" "${signing_dir}/cosign/key-${i}.pub"
done
if [[ "${TPMDD_VARIANT}" == gnome ]]; then
  current_flatpak_key=$(./scripts/flatpak-seed.sh --key)
  if [[ ${current_flatpak_key} != "${TPMDD_FLATPAK_KEY}" ]]; then
    echo "${board}: Flatpak snapshot changed during the build; rerun the build" >&2
    exit 1
  fi
fi
current_input_key=$("${state[@]}" "${input_args[@]}")
current_configuration_key=$("${state[@]}" key --path "${BOARD_DIR}/.config")
if [[ "${input_key}" != "${current_input_key}" || "${configuration_key}" != "${current_configuration_key}" ]]; then
  echo "${board}: inputs changed during the build; not recording an up-to-date result" >&2
  exit 1
fi

"${packages[@]}" commit --root "${PWD}" --board "${BOARD_DIR}" \
  --source "${BUILDROOT_SRC_DIR}" -- "${make_args[@]}"
build_key=$("${build_key_cmd[@]}")
"${state[@]}" save "${state_dir}/configure.json" --key "${configure_key}" --path "${BOARD_DIR}/.config"
"${state[@]}" save "${state_dir}/build.json" --key "${build_key}" "${outputs[@]}"
