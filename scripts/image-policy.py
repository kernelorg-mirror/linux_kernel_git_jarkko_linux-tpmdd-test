#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

import json
import re
import sys
from pathlib import Path


if len(sys.argv) < 4:
    sys.exit(f"usage: {sys.argv[0]} <directory> <image:tag> <public-key>...")

work = Path(sys.argv[1])
reference = sys.argv[2]
repo, _, tag = reference.rpartition(":")
if (
    not re.fullmatch(r"\w[\w.-]{0,127}", tag, re.ASCII)
    or "/" not in repo
    or "" in repo.split("/")
    or "@" in repo
    or any(char.isspace() for char in repo)
):
    sys.exit("TPMDD_TARGET_IMGREF must be a tagged registry reference")

keys = work / "cosign"
keys.mkdir()
trusted = []
requirements = []
for i, source in enumerate(sys.argv[3:]):
    pem = Path(source).read_bytes()
    if not re.fullmatch(
        rb"-----BEGIN PUBLIC KEY-----\r?\n[A-Za-z0-9+/=\r\n]+-----END PUBLIC KEY-----\s*", pem
    ):
        sys.exit(f"Expected a PEM public key: {source}")
    key = keys / f"key-{i}.pub"
    key.write_bytes(pem)
    trusted.append(f"/etc/pki/tpmdd/cosign/{key.name}")
    requirements.append({
        "type": "sigstoreSigned",
        "keyPath": str(key),
        "signedIdentity": {"type": "exactReference", "dockerReference": reference},
    })

policy = {
    "default": [{"type": "reject"}],
    "transports": {
        "docker": {repo: [{
            "type": "sigstoreSigned",
            "keyPaths": trusted,
            "signedIdentity": {"type": "matchRepository"},
        }]},
        "oci-archive": {
            "/run/initramfs/live/payload/image.tar": [{"type": "insecureAcceptAnything"}],
        },
    },
}
registries = {"docker": {repo: {"use-sigstore-attachments": True}}}
(work / "policy.json").write_text(json.dumps(policy, indent=4) + "\n")
(work / "registries.yaml").write_text(json.dumps(registries, indent=4) + "\n")
(work / "verify.json").write_text(json.dumps({"default": requirements}) + "\n")
