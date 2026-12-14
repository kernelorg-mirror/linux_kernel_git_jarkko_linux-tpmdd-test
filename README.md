# linux-tpmdd test suite

bootc container host for linux-tpmdd kernel testing. Builds a live ISO/image
and an OCI bootc image (`rootfs-oci-latest-<arch>-linux.oci-image.tar`).

## Project layout

- `br2-external/` — self-contained Buildroot definitions, board assets, packages,
  and patches.
- `configs/` — Buildroot board defconfigs.
- `linux/` — kernel configs.
- `overlay/` — default rootfs overlay. Select another one with `OVERLAY=<dir>`.
- `sdk/` — SDK toolchain defconfigs.
- `scripts/`, `Makefile`, `buildroot.patch` — workspace build orchestration.

Buildroot prepares and validates the rootfs. Workspace scripts then produce the
image manifest, live rootfs, and boot media, in that order.

## Building

### Host

```sh
make build BOARD=tpmdd_amd64
make build BOARD=tpmdd_arm64
```

After changing Buildroot package options, run `make clean` before rebuilding both
targets. Incremental builds do not rebuild reverse dependencies and may otherwise
combine incompatible binaries and libraries.

Artifacts under `build/<BOARD>/images/`:

- `tpmdd_amd64.iso` — live test and offline installation media (UEFI)
- `tpmdd_arm64.img` — live test and offline installation media (Raspberry Pi)
- `rootfs-oci-latest-<arch>-linux.oci-image.tar` — OCI bootc container (`containers.bootc=1`)
- `image.manifest` — imgref/digest metadata
- `ssh_config` — generated SSH client config

### SDK cache

`make sdk` prepares both toolchains. Use `make sdk-x86_64` or
`make sdk-aarch64` for one. Board builds select the SDK automatically.

```sh
export SDK_CACHE_DIR="$HOME/.cache/buildroot-sdk"  # default
make sdk-x86_64
make configure BOARD=tpmdd_amd64
```

Each `v1/<key>/` entry holds `manifest.json`, the original relocatable
`sdk.tar.gz` and its SHA-256 checksum. The key is the SHA-256 of the manifest.
Writers lock each key and publish complete entries by rename. Only share a
cache with trusted builders: the checksum detects damage, not malicious code.

The manifest records the pristine Buildroot version and source digest, the
resolved SDK configuration, `SOURCE_DATE_EPOCH`, `SDK_HOST_CFLAGS` (default
`-O2`), the recipe revision and the host platform and tool versions. Changes
to the board, overlay, other architecture, workspace path or `BUILDROOT_JOBS`
do not select a different SDK. Set toolchain options in `sdk/*_defconfig`;
SDK builds do not inherit arbitrary Make overrides.

For cross-machine builds, use the same pinned builder image and set
`SDK_BUILDER_ID` to its digest. A matching input key alone does not prove
byte-for-byte reproducibility. Compare archive checksums from clean builds
at the same build path: Buildroot embeds the original SDK location.

The workspace verifies each archive and relocates it under
`$(OUTPUT_DIR)/sdk/<key>/`. `make clean-sdk` removes local installations and
scratch files only. Keep the shared cache outside `OUTPUT_DIR`. To evict an
entry, remove its `v1/<key>/` directory when no builds are using it.
### OCI container

```sh
CONTAINER=docker ./scripts/container-build.sh
```

Builds every board defconfig. Downloads, ccache and SDK archives stay in
`tpmdd-cache`.
Export `TPMDD_VERSION` and/or `TPMDD_TARGET_IMGREF` to override the image version
and target image reference. Unset variables retain their build defaults.

## Running

Build first with `make build BOARD=<BOARD>`. `make burn` only writes an existing
image and requires `DEVICE`:

```sh
make burn BOARD=tpmdd_amd64 DEVICE=/dev/sdX
make burn BOARD=tpmdd_arm64 DEVICE=/dev/sdX
```

On live media, log in on a text console as `jarkko` without a password. Use
`sudo -i` for a root shell; direct root login is disabled. Installations
continue to use the account provisioned by the installer.

To SSH into the live image as `jarkko` with the generated key:

```sh
make ssh BOARD=tpmdd_amd64
```
