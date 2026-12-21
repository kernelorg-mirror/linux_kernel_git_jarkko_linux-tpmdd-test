# shellcheck shell=bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) Opinsys Oy 2026
# Copyright (C) 2026 Jarkko Sakkinen <jarkko@kernel.org>

flatpak_snapshot_error() {
  echo "$*; run make flatpak-update TPMDD_GNOME=1 TPMDD_BOARD=${TPMDD_BOARD}" >&2
  exit 1
}

flatpak_snapshot_input_key() (
  cd "$1" || exit 1
  local path
  local -a args=(--value format=flatpak-snapshot-v1 --value "arch=${TPMDD_TARGET_ARCH}")
  # Package-installed triggers are executable code, not remote configuration.
  for path in usr/share/tpmdd/flatpaks.list etc/flatpak usr/share/flatpak/remotes.d; do
    if [[ -e "${path}" || -L "${path}" ]]; then
      args+=(--path "${path}")
    else
      args+=(--value "absent=${path}")
    fi
  done
  python3 "${snapshot_state_tool}" key "${args[@]}"
)

flatpak_snapshot_init() {
  : "${TPMDD_TARGET_ARCH:?TPMDD_TARGET_ARCH is required}"
  : "${TPMDD_BOARD:?TPMDD_BOARD is required}"
  local project
  project=$(cd "${BASH_SOURCE%/*}/.." && pwd)
  snapshot_state_tool="${project}/scripts/state.py"
  snapshot_source="${project}/br2-external/board/tpmdd/gnome-overlay"
  manifest="${snapshot_source}/usr/share/tpmdd/flatpaks.list"
  remote="${snapshot_source}/usr/share/flatpak/remotes.d/flathub.flatpakrepo"
  export FLATPAK_CONFIG_DIR="${snapshot_source}/etc/flatpak"
  export FLATPAK_DATA_DIR="${snapshot_source}/usr/share/flatpak"
  cache_root=$(realpath -m -- "${TPMDD_FLATPAK_CACHE_DIR:-${HOME}/.cache/tpmdd/flatpak}")
  [[ -f "${manifest}" && -f "${remote}" ]] || flatpak_snapshot_error 'missing Flatpak manifest or remote'
  snapshot_input_key=$(flatpak_snapshot_input_key "${snapshot_source}")
  snapshot_root="${cache_root}/${TPMDD_TARGET_ARCH}/${snapshot_input_key}"
}

flatpak_snapshot_generation_key() (
  cd "$1" || exit 1
  python3 "${snapshot_state_tool}" key --value "input=${snapshot_input_key}" \
    --path flatpak --path refs
)

flatpak_snapshot_select() {
  local generation
  generation=$(readlink -- "${snapshot_root}/current") \
    || flatpak_snapshot_error "missing Flatpak snapshot for ${TPMDD_TARGET_ARCH}"
  [[ "${generation}" =~ ^generations/([0-9a-f]{64})\.[a-zA-Z0-9]+$ ]] \
    || flatpak_snapshot_error 'invalid Flatpak snapshot generation'
  snapshot_generation_key="${BASH_REMATCH[1]}"
  snapshot_dir="${snapshot_root}/${generation}"
  if [[ ! -d "${snapshot_dir}/flatpak/repo" || ! -s "${snapshot_dir}/refs" ]]; then
    flatpak_snapshot_error 'incomplete Flatpak snapshot'
  fi
  if ! (
    cd "${snapshot_dir}" || exit 1
    python3 "${snapshot_state_tool}" check state.json \
      --key "${snapshot_input_key}:${snapshot_generation_key}" \
      --path refs --metadata-path flatpak
  ); then
    flatpak_snapshot_error 'Flatpak snapshot integrity check failed'
  fi
}
