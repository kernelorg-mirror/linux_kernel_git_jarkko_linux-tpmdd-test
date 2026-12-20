#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

set -euo pipefail

: "${BINARIES_DIR:?BINARIES_DIR must be set by Buildroot}"
: "${HOST_DIR:?HOST_DIR must be set by Buildroot}"
: "${SOURCE_DATE_EPOCH:?SOURCE_DATE_EPOCH must be set by Buildroot}"
export SOURCE_DATE_EPOCH TZ=UTC
export PATH="${HOST_DIR}/bin:${HOST_DIR}/sbin:${PATH}"

state_helper="$(dirname -- "${BASH_SOURCE[0]}")/state.py"
oci_source="${1:?OCI archive is required}"
image_ref=latest
tpmdd_version="${TPMDD_VERSION:?TPMDD_VERSION is required}"
target_imgref="${TPMDD_TARGET_IMGREF:-quay.io/tpmdd/tpmdd:latest}"

work=$(mktemp -d "${BINARIES_DIR}/image-manifest.XXXXXX")
trap 'rm -rf -- "${work}"' EXIT
trap 'exit 1' HUP INT TERM

oci_digest=$(python3 "${state_helper}" oci-digest "${oci_source}")
python3 -c '
import json, sys
print(json.dumps(dict(zip(("imgref", "target_imgref", "digest", "version"), sys.argv[1:])),
                 separators=(",", ":")))
' "oci:${image_ref}" "${target_imgref}" "${oci_digest}" "${tpmdd_version}" \
  > "${work}/image.manifest"

mv -fT -- "${oci_source}" "${BINARIES_DIR}/image.tar"
mv -fT -- "${work}/image.manifest" "${BINARIES_DIR}/image.manifest"
