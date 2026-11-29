# linux-tpmdd test suite

bootc container host for linux-tpmdd kernel testing. Builds a live ISO/image
and an OCI bootc image (`rootfs-oci-latest-<arch>-linux.oci-image.tar`).

## Project layout

- `br2-external/` — self-contained Buildroot definitions, board assets, packages,
  patches, kernel configs, and rootfs overlay.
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

The runfd image target syncs the `runfd` kernel branch and the `main`
branches of the systemd, bubblewrap, and Podman forks into
`build/<BOARD>/runfd/`. Buildroot fetches `ucells` from kernel.org at the
revision pinned in its package recipe:

```sh
make runfd BOARD=tpmdd_amd64
make runfd BOARD=tpmdd_arm64
```

To test an unpublished kernel branch, set `TPMDD_RUNFD_LINUX_URL` to the
absolute path to the kernel repository. Building `ucells` requires host
Clang with BPF support.

After changing Buildroot package options, run `make clean` before rebuilding both
targets. Incremental builds do not rebuild reverse dependencies and may otherwise
combine incompatible binaries and libraries.

Artifacts under `build/<BOARD>/images/`:

- `tpmdd_amd64.iso` — live test and offline installation media (UEFI)
- `tpmdd_arm64.img` — live test and offline installation media (Raspberry Pi)
- `rootfs-oci-latest-<arch>-linux.oci-image.tar` — OCI bootc container (`containers.bootc=1`)
- `image.manifest` — imgref/digest metadata
- `ssh_config` — generated SSH client config

### OCI container

```sh
CONTAINER=docker ./scripts/container-build.sh
```

Builds every board defconfig; Buildroot downloads/ccache stay in `tpmdd-cache`.
Export `TPMDD_VERSION` and/or `TPMDD_TARGET_IMGREF` to override the image version
and target image reference. Unset variables retain their build defaults.

## Running

Build first with `make build BOARD=<BOARD>`. `make burn` only writes an existing
image and requires `DEVICE`:

```sh
make burn BOARD=tpmdd_amd64 DEVICE=/dev/sdX
make burn BOARD=tpmdd_arm64 DEVICE=/dev/sdX
```

Open a root SSH session with the generated client configuration:

```sh
make ssh BOARD=tpmdd_amd64
```
