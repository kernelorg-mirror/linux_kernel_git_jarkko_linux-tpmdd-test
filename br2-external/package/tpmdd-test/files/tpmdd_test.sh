#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

set -eu

workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT
trap 'exit 1' HUP INT TERM
cp -a /usr/lib/kselftests/. "$workdir/"

set -- -c tpm2

# CONFIG_TRUSTED_KEYS_TPM predates the TPMKey authPolicy decoder.
if { [ -x "$workdir/trusted-keys/validate.sh" ] ||
     [ -x "$workdir/trusted-keys/validate" ]; } &&
   [ -c /dev/tpm0 ] &&
   grep -qw tpm2_key_auth_policy /proc/kallsyms; then
  set -- "$@" -c trusted-keys
else
  echo "SKIP: trusted-keys requires the validator and TPM2 policy support"
fi

"$workdir/run_kselftest.sh" "$@"
