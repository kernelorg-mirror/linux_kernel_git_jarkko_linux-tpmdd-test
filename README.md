# linux-tpmdd-test

Live images for testing Linux TPM drivers on x86-64 UEFI systems and
Raspberry Pi 3 and 4 boards. [Buildroot] packages [linux-next] `master` and
its selftests. [puu-install] installs the [bootc] image offline.

| Board         | Live image        |
| ------------- | ----------------- |
| `tpmdd_x64`   | `tpmdd_x64.iso`   |
| `tpmdd_arm64` | `tpmdd_arm64.img` |

Core boots to a text console. GNOME logs `tpmdd` into a Wayland session
with 18 preinstalled Flatpak applications, including Ptyxis. Both live
images allow passwordless login and `sudo` for `tpmdd`.

Build targets: `make help`. Signing and publishing: [RELEASING.md].

## Installed disk layout

| Partition | Filesystem | Purpose                                |
| --------- | ---------- | -------------------------------------- |
| 1         | FAT32      | `/boot` (1 GiB)                        |
| 2         | ext4       | Root (remaining space, at least 8 GiB) |
| 3         | swap       | Hibernation (optional)                 |

Homes are stored in `/var/home` and use fscrypt v2.

## Kernel selftests

[tpmdd_test.sh] runs the `tpm2` kselftests as root. It also runs
`trusted-keys` if the validator and `/dev/tpm0` are available and the kernel
supports TPM 2.0 key policies.

`TRUSTED_KEYS_EMPTY_OWNER=1` enables hierarchy tests on TPMs with empty owner
authorization. The dm-crypt tests require a free loop device.

## Credits

The GNOME, NVIDIA and Flatpak packaging is adapted from [Puu OS].

[Buildroot]: https://buildroot.org/
[linux-next]:
  https://git.kernel.org/pub/scm/linux/kernel/git/next/linux-next.git/
[puu-install]: https://github.com/puu-os/install
[bootc]: https://bootc.dev/
[RELEASING.md]: RELEASING.md
[tpmdd_test.sh]: br2-external/package/tpmdd-test/files/tpmdd_test.sh
[Puu OS]: https://github.com/puu-os/bootc
