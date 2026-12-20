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
shift
image_ref=latest
tpmdd_version="${TPMDD_VERSION:?TPMDD_VERSION is required}"
target_imgref=${TPMDD_TARGET_IMGREF:?TPMDD_TARGET_IMGREF is required}

work=$(mktemp -d "${BINARIES_DIR}/image-manifest.XXXXXX")
trap 'rm -rf -- "${work}"' EXIT
trap 'exit 1' HUP INT TERM

oci_digest=$(python3 "${state_helper}" oci-digest "${oci_source}")
if (($#)); then
  : "${TPMDD_SIGNING_DIR:?Missing signing policy}"
  skopeo="${HOST_DIR}/bin/skopeo"
  source_ref="oci-archive:${oci_source}:${image_ref}"
  for key in "$@"; do
    "${skopeo}" --insecure-policy copy --preserve-digests \
      --sign-by-sigstore-private-key "${key}" --sign-identity "${target_imgref}" \
      --sign-passphrase-file /dev/null "${source_ref}" "dir:${work}/next"
    rm -rf -- "${work}/image.signed"
    mv -T -- "${work}/next" "${work}/image.signed"
    source_ref="dir:${work}/image.signed"
  done
  "${skopeo}" --policy "${TPMDD_SIGNING_DIR}/verify.json" copy --preserve-digests \
    --remove-signatures "${source_ref}" "dir:${work}/verified"
  cp -R -- "${TPMDD_SIGNING_DIR}/cosign" "${work}/cosign"
fi
python3 -c '
import json, sys
print(json.dumps(dict(zip(("imgref", "target_imgref", "digest", "version"), sys.argv[1:])),
                 separators=(",", ":")))
' "oci:${image_ref}" "${target_imgref}" "${oci_digest}" "${tpmdd_version}" \
  > "${work}/image.manifest"

for name in cosign image.signed; do
  if [[ -e "${BINARIES_DIR}/${name}" || -L "${BINARIES_DIR}/${name}" ]]; then
    mv -T -- "${BINARIES_DIR}/${name}" "${work}/old-${name}"
  fi
  if (($#)); then
    mv -T -- "${work}/${name}" "${BINARIES_DIR}/${name}"
  fi
done
mv -fT -- "${oci_source}" "${BINARIES_DIR}/image.tar"
mv -fT -- "${work}/image.manifest" "${BINARIES_DIR}/image.manifest"
