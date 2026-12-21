#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) Opinsys Oy 2026
# Copyright (C) 2026 Jarkko Sakkinen <jarkko@kernel.org>

set -euo pipefail

# shellcheck source=scripts/flatpak-snapshot.sh
. "${BASH_SOURCE%/*}/flatpak-snapshot.sh"
flatpak_snapshot_init
if [[ ${1:-} == --key ]]; then
  if [[ ! -e "${snapshot_root}/current" && ! -L "${snapshot_root}/current" ]]; then
    "${BASH_SOURCE%/*}/flatpak-update.sh" >&2
  fi
  flatpak_snapshot_select
  printf '%s\n' "${snapshot_generation_key}"
  exit 0
fi

: "${TARGET_DIR:?TARGET_DIR must be set to the Buildroot target}"
: "${DEST_DIR:?DEST_DIR must be set to the staging directory}"
if [[ $(flatpak_snapshot_input_key "${TARGET_DIR}") != "${snapshot_input_key}" ]]; then
  echo 'Flatpak configuration differs from the build target; rebuild the target' >&2
  exit 1
fi
flatpak_snapshot_select
if [[ ${snapshot_generation_key} != "${TPMDD_FLATPAK_KEY:?missing build snapshot key}" ]]; then
  echo 'Flatpak snapshot changed during the build; rerun the build' >&2
  exit 1
fi
mkdir "${DEST_DIR}/flatpak"
cp -a -- "${snapshot_dir}/flatpak/." "${DEST_DIR}/flatpak/"
