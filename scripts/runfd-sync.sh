#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

set -euo pipefail

if (($# != 1)); then
  echo "usage: $0 <runfd_dir>" >&2
  exit 1
fi

runfd_dir=$1

: "${TPMDD_RUNFD_LINUX_URL:?TPMDD_RUNFD_LINUX_URL is required}"
: "${TPMDD_RUNFD_LINUX_REF:?TPMDD_RUNFD_LINUX_REF is required}"
: "${TPMDD_RUNFD_SYSTEMD_URL:?TPMDD_RUNFD_SYSTEMD_URL is required}"
: "${TPMDD_RUNFD_SYSTEMD_REF:?TPMDD_RUNFD_SYSTEMD_REF is required}"
: "${TPMDD_RUNFD_BUBBLEWRAP_URL:?TPMDD_RUNFD_BUBBLEWRAP_URL is required}"
: "${TPMDD_RUNFD_BUBBLEWRAP_REF:?TPMDD_RUNFD_BUBBLEWRAP_REF is required}"
: "${TPMDD_RUNFD_PODMAN_URL:?TPMDD_RUNFD_PODMAN_URL is required}"
: "${TPMDD_RUNFD_PODMAN_REF:?TPMDD_RUNFD_PODMAN_REF is required}"

sync_repo() {
  local name=$1
  local url=$2
  local ref=$3
  local dest="${runfd_dir}/${name}"

  echo "runfd: syncing ${name} (${url} @ ${ref})"
  if [[ ! -d "${dest}/.git" ]]; then
    rm -rf "${dest}"
    mkdir -p "${dest}"
    if ! (
      cd "${dest}"
      git init -q
      git remote add origin "${url}"
      git fetch --depth 1 origin "${ref}"
      git checkout -q --detach FETCH_HEAD
    ); then
      rm -rf "${dest}"
      return 1
    fi
    return 0
  fi

  (
    cd "${dest}"
    git remote set-url origin "${url}"
    git fetch --depth 1 origin "${ref}"
    git reset -q --hard FETCH_HEAD
    git clean -ffdx -q
  )
}

mkdir -p "${runfd_dir}"
sync_repo linux "${TPMDD_RUNFD_LINUX_URL}" "${TPMDD_RUNFD_LINUX_REF}"
sync_repo systemd "${TPMDD_RUNFD_SYSTEMD_URL}" "${TPMDD_RUNFD_SYSTEMD_REF}"
sync_repo bubblewrap "${TPMDD_RUNFD_BUBBLEWRAP_URL}" "${TPMDD_RUNFD_BUBBLEWRAP_REF}"
sync_repo podman "${TPMDD_RUNFD_PODMAN_URL}" "${TPMDD_RUNFD_PODMAN_REF}"
