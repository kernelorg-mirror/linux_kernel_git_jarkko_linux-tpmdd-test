#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>
#
# Cross-verification test for TPM2 asymmetric trusted keys.

set -e

WORK=$(mktemp -d)
persistent_handle=
TPM2_KEY=
X509_KEY=
cleanup()
{
  rc=$?
  if [ -n "$TPM2_KEY" ]; then
    keyctl unlink "$TPM2_KEY" @s >/dev/null 2>&1 || true
  fi
  if [ -n "$X509_KEY" ]; then
    keyctl unlink "$X509_KEY" @s >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
  if [ -n "$persistent_handle" ]; then
    tpm2sh delete "$persistent_handle" || true
  fi
  exit "$rc"
}
trap cleanup EXIT

openssl ecparam -genkey -name prime256v1 -noout -out "$WORK/ec_key.pem"

handle=$(tpm2sh create-primary ecc-nist-p256:sha256)
tpm2sh evict "$handle" 81000001
persistent_handle=81000001

tpm2sh import --loadable 81000001 \
  -I "$WORK/ec_key.pem" \
  -O "$WORK/tpm2_key.pem"
openssl asn1parse -inform pem -in "$WORK/tpm2_key.pem" \
  -noout -out "$WORK/tpm2_key.der"
TPM2_HEX=$(od -An -tx1 "$WORK/tpm2_key.der" | tr -d ' \n')

openssl req -new -x509 -key "$WORK/ec_key.pem" \
  -out "$WORK/cert.pem" -days 1 \
  -subj "/CN=tpm2_asymmetric_test" -sha256
openssl x509 -in "$WORK/cert.pem" -outform der -out "$WORK/cert.der"

TPM2_KEY=$(keyctl add trusted "tpm2_asymmetric" "load $TPM2_HEX" @s)
X509_KEY=$(keyctl padd asymmetric "x509_ecdsa" @s < "$WORK/cert.der")

keyctl pkey_query "$TPM2_KEY" 0 enc=x962 hash=sha256 >/dev/null

printf "tpm2 asymmetric cross-verification test data" > "$WORK/testdata"
openssl dgst -sha256 -binary "$WORK/testdata" > "$WORK/hash.bin"

keyctl pkey_sign "$TPM2_KEY" 0 "$WORK/hash.bin" enc=x962 hash=sha256 \
  > "$WORK/sig_tpm.der"
keyctl pkey_verify "$X509_KEY" 0 "$WORK/hash.bin" "$WORK/sig_tpm.der" \
  enc=x962 hash=sha256
echo "PASS: TPM2 key signed, X.509 key verified"

openssl dgst -sha256 -sign "$WORK/ec_key.pem" \
  -out "$WORK/sig_sw.der" "$WORK/testdata"
keyctl pkey_verify "$TPM2_KEY" 0 "$WORK/hash.bin" "$WORK/sig_sw.der" \
  enc=x962 hash=sha256
echo "PASS: OpenSSL signed, TPM2 key verified"
