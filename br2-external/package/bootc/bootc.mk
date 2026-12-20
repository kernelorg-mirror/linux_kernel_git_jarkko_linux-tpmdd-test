################################################################################
#
# bootc
#
################################################################################

BOOTC_VERSION = 1.17.6
BOOTC_SITE = $(call github,bootc-dev,bootc,v$(BOOTC_VERSION))
BOOTC_LICENSE = Apache-2.0 OR MIT
BOOTC_LICENSE_FILES = LICENSE-APACHE LICENSE-MIT

BOOTC_DEPENDENCIES = \
	host-dracut \
	host-pkgconf \
	composefs \
	openssl \
	libostree \
	util-linux \
	zstd

BOOTC_CARGO_BUILD_OPTS = \
	--package bootc \
	--package bootc-initramfs-setup \
	--package system-reinstall-bootc \
	--no-default-features --features bootc/install-to-disk

ifeq ($(BR2_PACKAGE_BOOTC_SELINUX),y)
# selinux-sys uses bindgen to generate bindings from the target headers.
BOOTC_DEPENDENCIES += host-clang libselinux
BOOTC_CARGO_BUILD_OPTS += --features bootc/selinux
BOOTC_CARGO_ENV = \
	LIBCLANG_PATH=$(HOST_DIR)/lib \
	TARGET_SYSROOT=$(STAGING_DIR)
endif

# Upstream's `make install` chains through `bin -> manpages`, which re-invokes
# cargo to run xtask + dump CLI JSON; that second cargo run uses bare host
# pkg-config and cannot find the cross-built ostree-1.pc, so it fails. Install
# the artifacts cargo-package already produced and skip manpages/completions.
define BOOTC_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 \
		$(@D)/target/$(RUSTC_TARGET_NAME)/release/bootc \
		$(TARGET_DIR)/usr/bin/bootc
	$(INSTALL) -D -m 0755 \
		$(@D)/target/$(RUSTC_TARGET_NAME)/release/system-reinstall-bootc \
		$(TARGET_DIR)/usr/bin/system-reinstall-bootc
	$(INSTALL) -D -m 0755 \
		$(@D)/target/$(RUSTC_TARGET_NAME)/release/bootc-initramfs-setup \
		$(TARGET_DIR)/usr/lib/bootc/initramfs-setup
	$(INSTALL) -D -m 0755 \
		$(@D)/crates/initramfs/dracut/module-setup.sh \
		$(TARGET_DIR)/usr/lib/dracut/modules.d/51bootc/module-setup.sh
	$(INSTALL) -D -m 0644 -t \
		$(TARGET_DIR)/usr/lib/systemd/system \
		$(@D)/crates/initramfs/bootc-root-setup.service
	$(INSTALL) -D -m 0755 \
		$(@D)/crates/cli/bootc-generator-stub \
		$(TARGET_DIR)/usr/lib/systemd/system-generators/bootc-systemd-generator
	mkdir -p $(TARGET_DIR)/usr/lib/bootc/bound-images.d
	mkdir -p $(TARGET_DIR)/usr/lib/bootc/kargs.d
	mkdir -p $(TARGET_DIR)/usr/lib/bootc/install
	$(INSTALL) -D -m 0644 -t $(TARGET_DIR)/usr/lib/systemd/system \
		$(wildcard $(@D)/systemd/*.service) \
		$(wildcard $(@D)/systemd/*.timer) \
		$(wildcard $(@D)/systemd/*.path) \
		$(wildcard $(@D)/systemd/*.target)
	rm -rf $(TARGET_DIR)/usr/share/doc/bootc/baseimage/dracut \
		$(TARGET_DIR)/usr/share/doc/bootc/baseimage/systemd
	mkdir -p $(TARGET_DIR)/usr/share/doc/bootc/baseimage
	cp -Prf $(@D)/baseimage/dracut \
		$(TARGET_DIR)/usr/share/doc/bootc/baseimage/dracut
	cp -Prf $(@D)/baseimage/systemd \
		$(TARGET_DIR)/usr/share/doc/bootc/baseimage/systemd
endef

$(eval $(cargo-package))
