# linux-tpmdd test suite

This project builds live images for testing the Linux TPM drivers on x86-64
UEFI systems and Raspberry Pi boards. You can boot the test kernel and run
its selftests without installing it on the machine.

[Buildroot](https://buildroot.org/) builds the kernel from [linux-tpmdd] and
installs the [test scripts](br2-external/package/tpmdd-test/files). Each build
also produces a [bootc](https://bootc.dev/) container image for offline
installation.

[linux-tpmdd]:
  https://git.kernel.org/pub/scm/linux/kernel/git/jarkko/linux-tpmdd.git/

## Build

On Linux, build a live ISO for an x86-64 UEFI system:

    make build TPMDD_BOARD=tpmdd_x64 TPMDD_COSIGN_KEY_CMD=

For a Raspberry Pi, build a disk image instead:

    make build TPMDD_BOARD=tpmdd_arm64 TPMDD_COSIGN_KEY_CMD=

Both commands build Core. Set `TPMDD_GNOME=1` to build the GNOME variant:

    make build TPMDD_BOARD=tpmdd_x64 TPMDD_GNOME=1 TPMDD_COSIGN_KEY_CMD=

The GNOME variant runs GNOME Shell 50 on Wayland with Mutter, GDM, Xwayland,
Mesa, GLVND, PipeWire and the GNOME and GTK desktop portals.

The GNOME, NVIDIA and Flatpak packaging is adapted from
[Puu OS](https://github.com/puu-os/bootc).

GNOME live media ship with 18 Flatpak apps, including Ptyxis, Flatseal and
Epiphany. `puu-install` copies the Flatpak store from the live system.
The OCI archive includes Flatpak and the Flathub remote but not the store.

Direct GNOME builds require `flatpak` on the host. The first build downloads
apps and runtimes from Flathub. Later builds reuse a snapshot for each
architecture under `~/.cache/tpmdd/flatpak/`. Set `TPMDD_FLATPAK_CACHE_DIR`
to change the cache location. To refresh the snapshot before rebuilding, run:

    make flatpak-update TPMDD_GNOME=1 TPMDD_BOARD=tpmdd_x64

On x64 and arm64, GNOME includes NVIDIA 620.73.04 for supported discrete
GPUs. It uses NVIDIA's open kernel modules, GSP firmware and proprietary
userspace libraries. GNOME disables Nouveau, including in the initramfs.
Core retains Nouveau. Neither variant includes CUDA or the NVIDIA Container
Toolkit.

The output directory depends on the variant:

- Core: `build/<TPMDD_BOARD>/images/`
- GNOME: `build/<TPMDD_BOARD>-gnome/images/`

Each contains `tpmdd_x64.iso` or `tpmdd_arm64.img`, the OCI archive `image.tar`,
image metadata in `image.manifest` and the SSH configuration `ssh_config`.

Use the same `TPMDD_GNOME` setting for `configure`, `build`, `publish`,
`burn` and `ssh`. The variants share SDKs, ccache and downloads.

To build both images in Docker, run:

    TPMDD_COSIGN_KEY_CMD= ./scripts/container-build.sh

The container runs in the background. It copies each board's images to
`build/` and keeps downloads, compiler cache and SDK archives in `tpmdd-cache`.
The defaults are `TPMDD_CONTAINER=docker`, `TPMDD_CONTAINER_CPUS=8` and
`TPMDD_CONTAINER_MEMORY=16G`.

### Signing

Set `TPMDD_COSIGN_KEY_CMD` for every build. Leave it empty for an unsigned
image. Otherwise, supply a Bash command that prints one or more encrypted
Cosign or Sigstore PEM private keys. `TPMDD_PASSWORD_CMD` must print their
shared signing passphrase on one line, not your Quay login password.
Both commands run on the host, even for Docker builds.

    make build TPMDD_BOARD=tpmdd_x64 \
        TPMDD_COSIGN_KEY_CMD='pass show net/quay.io/tpmdd/key' \
        TPMDD_PASSWORD_CMD='pass show net/quay.io/tpmdd/key-passphrase'

By default, signed builds reject missing or empty passphrases. For keys with
an empty passphrase, omit `TPMDD_PASSWORD_CMD` and set
`TPMDD_PASSWORD_ALLOW_EMPTY=1`. A failed command always stops the build.

Buildroot's Skopeo signs and verifies `image.signed/` with every key.
The image trusts any of the public keys in `cosign/` for updates from the
configured repository. The offline installer still checks `image.tar` by
its digest.

### Publish

After a signed build, log in with the board's Buildroot Skopeo and publish:

    build/tpmdd_x64/host/bin/skopeo login quay.io
    make publish TPMDD_BOARD=tpmdd_x64

`make publish` verifies the signatures, uploads the image and its signatures,
then checks the remote digest. It neither rebuilds nor requires private keys.

Core publishes to `quay.io/tpmdd/core:latest` and GNOME to
`quay.io/tpmdd/gnome:latest`. Publishing another board replaces the tag for
that variant. If you set `TPMDD_TARGET_IMGREF` for the build, use the same
value here.

## Boot

Replace `/dev/sdX` with the whole USB drive or SD card. `make burn` writes the
existing image to that device and **overwrites its contents**. It does not
rebuild the image.

    make burn TPMDD_BOARD=tpmdd_x64 TPMDD_DEVICE=/dev/sdX

Boot from the drive. Core prompts for a login: enter `tpmdd` without a
password. GNOME live media log `tpmdd` into the Wayland desktop automatically.
Use Ctrl+Alt+F2 for a text console.

Direct root login is disabled. The live user can run `sudo -i` without a
password. An installed system uses the account you created in the installer.

To connect to `tpmdd.local` with the key generated by the build, run this on
the build host:

    make ssh TPMDD_BOARD=tpmdd_x64

## Kernel selftests

On the test machine, run the TPM 2.0 smoke, space, asynchronous I/O and
`io_uring` tests:

    sudo tpmdd_test.sh

The script also runs the `trusted-keys` selftests when the image includes them
and the running kernel supports them.

If the TPM owner authorization is empty, enable the hierarchy tests, including
`PolicyOR` recovery and signed `PolicyAuthorize` policies. The dm-crypt tests
need a free loop device.

    sudo TRUSTED_KEYS_EMPTY_OWNER=1 tpmdd_test.sh

## Configuration

`make list` shows the boards in [configs](configs). The [linux](linux)
directory holds their kernel configurations. Set `TPMDD_OVERLAY=<dir>` to
replace the default [root filesystem overlay](overlay). Set `TPMDD_FORCE=1`
to run an incremental build even if the image is up to date.

`TPMDD_VERSION` stays at `1`. The OCI digest identifies each build.
`TPMDD_GNOME=1` replaces `TPMDD_WAYLAND=1` and applies
[the shared GNOME fragment](configs/gnome.fragment) to either board.
`VARIANT_ID` in `/etc/os-release` identifies the running variant.

After changing Buildroot package options, run `make clean` before rebuilding.
An incremental build can otherwise leave programs linked against incompatible
libraries.

## SDK cache

Each board selects its [Buildroot SDK](br2-sdk) automatically. Both SDKs
include GCC, LLVM, Clang and LLD. Board builds use GCC by default.

To build an SDK in advance, run `make sdk-x86_64` or `make sdk-aarch64`.
`make sdk` builds both.

Board and SDK builds share downloads, ccache and toolchain archives under
`~/.cache/br2-sdk/`. Set `SDK_CACHE_DIR` to relocate the entire cache.
`make clean-sdk` removes `build/br2-sdk/` without deleting the cache.
