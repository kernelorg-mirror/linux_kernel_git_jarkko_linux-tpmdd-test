#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

set -euo pipefail

: "${TPMDD_COSIGN_KEY_CMD?Set TPMDD_COSIGN_KEY_CMD (empty for unsigned builds)}"
export -n TPMDD_COSIGN_KEY_CMD
secrets_dir=
if [[ -n "${TPMDD_COSIGN_KEY_CMD}" ]]; then
  tmp=/dev/shm
  [[ ${OSTYPE} != darwin* ]] || tmp=${TMPDIR:-/tmp}
  secrets_dir=$(mktemp -d "${tmp}/tpmdd-signing.XXXXXX")
  trap 'rm -rf -- "${secrets_dir}"' EXIT
  trap 'exit 1' HUP INT TERM
  (
    umask 077
    bash -euo pipefail -c "${TPMDD_COSIGN_KEY_CMD}" > "${secrets_dir}/keys"
    if [[ ! -s "${secrets_dir}/keys" ]]; then
      echo 'TPMDD_COSIGN_KEY_CMD returned no keys' >&2
      exit 1
    fi
  )
fi
