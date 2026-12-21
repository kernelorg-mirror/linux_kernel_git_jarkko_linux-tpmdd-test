# Releasing bootc images

## Signing keys

```sh
export TPMDD_COSIGN_KEY_CMD='pass show net/quay.io/tpmdd/private'
export TPMDD_PASSWORD_ALLOW_EMPTY=1
```

## Core: `quay.io/tpmdd/core:latest`

```sh
make build TPMDD_BOARD=tpmdd_x64 TPMDD_GNOME=0
build/tpmdd_x64/host/bin/skopeo login quay.io
make publish TPMDD_BOARD=tpmdd_x64 TPMDD_GNOME=0
```

## GNOME: `quay.io/tpmdd/gnome:latest`

```sh
make build TPMDD_BOARD=tpmdd_x64 TPMDD_GNOME=1
build/tpmdd_x64-gnome/host/bin/skopeo login quay.io
make publish TPMDD_BOARD=tpmdd_x64 TPMDD_GNOME=1
```
