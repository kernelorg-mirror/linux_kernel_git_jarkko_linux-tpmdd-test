#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

set -euo pipefail

: "${BOARD_DIR:?BOARD_DIR is required}"
: "${BUILDROOT_PATCH_LOCK:?BUILDROOT_PATCH_LOCK is required}"
: "${TPMDD_TARGET_IMGREF:?TPMDD_TARGET_IMGREF is required}"
unset TPMDD_COSIGN_KEY_CMD TPMDD_PASSWORD_CMD

mkdir -p "$(dirname -- "${BUILDROOT_PATCH_LOCK}")"
exec 9>"${BUILDROOT_PATCH_LOCK%.patch}.build"
flock 9

images="${BOARD_DIR}/images"
signed="${images}/image.signed"
skopeo="${BOARD_DIR}/host/bin/skopeo"
shopt -s nullglob
keys=("${images}/cosign/"key-*.pub)
signatures=("${signed}/"signature-*)
if [[ ! -s "${images}/image.manifest" || ! -s "${signed}/manifest.json" ||
      ${#keys[@]} == 0 || ${#keys[@]} != "${#signatures[@]}" ]]; then
  echo "Expected a signed image and matching public keys in ${images}" >&2
  exit 1
fi
if [[ ! -x "${skopeo}" ]]; then
  echo "Buildroot Skopeo not found: ${skopeo}" >&2
  exit 1
fi

work=$(mktemp -d "${BOARD_DIR}/publish.XXXXXX")
trap 'rm -rf -- "${work}"' EXIT
trap 'exit 1' HUP INT TERM

python3 scripts/image-policy.py "${work}" "${TPMDD_TARGET_IMGREF}" "${keys[@]}"
copy=("${skopeo}" --tmpdir "${work}" --policy "${work}/verify.json"
  --registries.d "${work}" copy --preserve-digests)
"${copy[@]}" "dir:${signed}" "dir:${work}/verified"
digest=$("${skopeo}" manifest-digest "${work}/verified/manifest.json")
python3 - "${TPMDD_TARGET_IMGREF}" "${digest}" "${images}/image.manifest" <<'PY'
import json
import sys

_, target, digest, path = sys.argv
with open(path) as source:
    manifest = json.load(source)
if manifest["target_imgref"] != target or manifest["digest"] != digest:
    sys.exit("Signed image or destination does not match image.manifest")
PY

destination="docker://${TPMDD_TARGET_IMGREF}"
"${copy[@]}" "dir:${work}/verified" "${destination}"
"${skopeo}" inspect --raw "${destination}" > "${work}/remote.json"
remote=$("${skopeo}" manifest-digest "${work}/remote.json")
if [[ "${remote}" != "${digest}" ]]; then
  echo "${TPMDD_TARGET_IMGREF}: expected ${digest}, got ${remote}" >&2
  exit 1
fi
printf 'Published %s (%s)\n' "${TPMDD_TARGET_IMGREF}" "${digest}"
