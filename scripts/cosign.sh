#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

set -euo pipefail

: "${TPMDD_COSIGN_KEY_CMD?Set TPMDD_COSIGN_KEY_CMD (empty for unsigned builds)}"
export -n TPMDD_COSIGN_KEY_CMD TPMDD_PASSWORD_CMD
secrets_dir=
if [[ -n "${TPMDD_COSIGN_KEY_CMD}" ]]; then
  allow_empty=${TPMDD_PASSWORD_ALLOW_EMPTY:-0}
  case ${allow_empty} in
    0|1) ;;
    *) echo 'TPMDD_PASSWORD_ALLOW_EMPTY must be 0 or 1' >&2; exit 1 ;;
  esac
  tmp=/dev/shm
  [[ ${OSTYPE} != darwin* ]] || tmp=${TMPDIR:-/tmp}
  secrets_dir=$(mktemp -d "${tmp}/tpmdd-signing.XXXXXX")
  trap 'rm -rf -- "${secrets_dir}"' EXIT
  trap 'exit 1' HUP INT TERM
  (
    umask 077
    passphrase_file="${secrets_dir}/passphrase"
    bash -euo pipefail -c "${TPMDD_PASSWORD_CMD:-}" | LC_ALL=C awk '
      NR > 1 {
        print "TPMDD_PASSWORD_CMD must print a single line" > "/dev/stderr"
        exit 1
      }
      { sub(/\r$/, ""); printf "%s", $0 }
    ' > "${passphrase_file}"
    if [[ ! -s "${passphrase_file}" && ${allow_empty} != 1 ]]; then
      echo 'Set TPMDD_PASSWORD_CMD or explicitly allow an empty signing passphrase with TPMDD_PASSWORD_ALLOW_EMPTY=1' >&2
      exit 1
    fi
    bash -euo pipefail -c "${TPMDD_COSIGN_KEY_CMD}" > "${secrets_dir}/keys"
    if [[ ! -s "${secrets_dir}/keys" ]]; then
      echo 'TPMDD_COSIGN_KEY_CMD returned no keys' >&2
      exit 1
    fi
  )
fi
