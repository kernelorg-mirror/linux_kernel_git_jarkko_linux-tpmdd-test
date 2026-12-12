# SPDX-License-Identifier: GPL-2.0-or-later

CHROMIUM_VERSION = 159.0.8154.58
CHROMIUM_SITE = https://commondatastorage.googleapis.com/chromium-browser-official
CHROMIUM_SOURCE = chromium-$(CHROMIUM_VERSION).tar.xz
CHROMIUM_LICENSE = BSD-3-Clause and others
CHROMIUM_LICENSE_FILES = LICENSE

# Rust and Crubit share compiler internals and must come from the same build.
CHROMIUM_RUST_VERSION = 96a18bf5ffa2b24f9cf3d1c731a9eb121c1acad9-4-llvmorg-24-init-17044-gc3223914
CHROMIUM_RUST_SOURCE = rust-toolchain-$(CHROMIUM_RUST_VERSION).tar.xz
CHROMIUM_EXTRA_DOWNLOADS = \
	https://commondatastorage.googleapis.com/chromium-browser-clang/Linux_x64/$(CHROMIUM_RUST_SOURCE)

CHROMIUM_DEPENDENCIES = host-clang host-compiler-rt host-dbus host-libffi \
	host-libglib2 host-libnss host-lld host-ninja host-pkgconf \
	host-gn host-python3 alsa-lib at-spi2-core ca-certificates dbus \
	fontconfig freetype libdrm libffi libglib2 libnss libxkbcommon mesa3d \
	wayland weston

CHROMIUM_HOST_TRIPLE = $(shell $(HOSTCC_NOCCACHE) -dumpmachine)
CHROMIUM_TOOLS = $(@D)/buildroot-toolchain
CHROMIUM_TARGET_ARGS = --target=$(TOOLCHAIN_EXTERNAL_PREFIX) \
	--gcc-toolchain=$(TOOLCHAIN_EXTERNAL_INSTALL_DIR) --sysroot=$(STAGING_DIR)
CHROMIUM_HOST_ARGS = --target=$(CHROMIUM_HOST_TRIPLE)
CHROMIUM_ENV = $(HOST_MAKE_ENV) \
	CC="$(CHROMIUM_TOOLS)/target-clang" \
	CXX="$(CHROMIUM_TOOLS)/target-clang++" \
	AR="$(HOST_DIR)/bin/llvm-ar" \
	NM="$(HOST_DIR)/bin/llvm-nm" \
	BUILD_CC="$(CHROMIUM_TOOLS)/host-clang" \
	BUILD_CXX="$(CHROMIUM_TOOLS)/host-clang++" \
	BUILD_LDFLAGS="$(HOST_LDFLAGS)" \
	BUILD_AR="$(HOST_DIR)/bin/llvm-ar" \
	BUILD_NM="$(HOST_DIR)/bin/llvm-nm"

# Rust's -Clinker needs a single executable path. GN supplies the linker
# flags separately from compilation flags, unlike the Buildroot wrapper.
define CHROMIUM_CLANG_DRIVER
	printf '%s\n' '#!/bin/sh' 'exec "$(HOST_DIR)/bin/$(2).br_real" $(3) "$$@"' \
		> $(CHROMIUM_TOOLS)/$(1)
	chmod 0755 $(CHROMIUM_TOOLS)/$(1)
endef

# Use the standard V8 snapshot to avoid building Blink twice.
CHROMIUM_GN_ARGS = \
	is_official_build=true \
	is_debug=false \
	chrome_pgo_phase=0 \
	symbol_level=0 \
	blink_symbol_level=0 \
	v8_symbol_level=0 \
	target_cpu="x64" \
	linux_x64_clang_target="$(TOOLCHAIN_EXTERNAL_PREFIX)" \
	use_sysroot=false \
	target_sysroot="$(STAGING_DIR)" \
	custom_toolchain="//build/toolchain/linux/unbundle:default" \
	host_toolchain="//build/toolchain/linux/unbundle:host" \
	v8_snapshot_toolchain="//build/toolchain/linux/unbundle:host" \
	clang_base_path="$(HOST_DIR)" \
	clang_use_chrome_plugins=false \
	use_clang_modules=false \
	use_unified_system_module=false \
	use_system_libffi=true \
	pkg_config="$(HOST_DIR)/bin/pkgconf" \
	host_pkg_config="$(HOST_DIR)/bin/pkgconf" \
	ozone_auto_platforms=false \
	ozone_platform_wayland=true \
	ozone_platform_x11=false \
	use_libpci=false \
	use_gtk=false \
	use_pangocairo=false \
	use_qt5=false \
	use_qt6=false \
	use_cups=false \
	use_kerberos=false \
	use_alsa=true \
	use_pulseaudio=false \
	rtc_use_pipewire=false \
	use_vaapi=false \
	use_v4l2_codec=false \
	enable_widevine=false \
	use_v8_context_snapshot=false \
	v8_use_metagen=false

# Use the release tarball's Node, whose version Chromium checks exactly.
define CHROMIUM_CONFIGURE_CMDS
	$(INSTALL) -d $(CHROMIUM_TOOLS) $(@D)/third_party/rust-toolchain
	$(call CHROMIUM_CLANG_DRIVER,target-clang,clang,$(CHROMIUM_TARGET_ARGS))
	$(call CHROMIUM_CLANG_DRIVER,target-clang++,clang++,--driver-mode=g++ $(CHROMIUM_TARGET_ARGS))
	$(call CHROMIUM_CLANG_DRIVER,host-clang,clang,$(CHROMIUM_HOST_ARGS))
	$(call CHROMIUM_CLANG_DRIVER,host-clang++,clang++,--driver-mode=g++ $(CHROMIUM_HOST_ARGS))
	$(TAR) -xf $(CHROMIUM_DL_DIR)/$(CHROMIUM_RUST_SOURCE) \
		-C $(@D)/third_party/rust-toolchain
	$(TAR) -xf $(@D)/third_party/node/linux/node-linux-x64.tar.gz \
		-C $(@D)/third_party/node/linux node-linux-x64/bin/node
	cd $(@D) && $(CHROMIUM_ENV) $(HOST_DIR)/bin/gn gen out/Release \
		--fail-on-unused-args --args='$(CHROMIUM_GN_ARGS)'
endef

define CHROMIUM_BUILD_CMDS
	$(CHROMIUM_ENV) $(HOST_DIR)/bin/ninja -C $(@D)/out/Release \
		-j $(PARALLEL_JOBS) chrome
endef

define CHROMIUM_USERS
	tpmdd-chromium -1 tpmdd-chromium -1 * /var/lib/tpmdd-chromium - - Chromium test session
endef

define CHROMIUM_INSTALL_TARGET_CMDS
	$(INSTALL) -d $(TARGET_DIR)/usr/lib/chromium/locales $(TARGET_DIR)/usr/bin
	$(INSTALL) -m 0755 $(@D)/out/Release/chrome $(TARGET_DIR)/usr/lib/chromium/chromium
	$(INSTALL) -m 0755 $(@D)/out/Release/chrome_crashpad_handler $(TARGET_DIR)/usr/lib/chromium/
	$(INSTALL) -m 0644 $(@D)/out/Release/*.pak $(@D)/out/Release/icudtl.dat \
		$(@D)/out/Release/snapshot_blob.bin $(TARGET_DIR)/usr/lib/chromium/
	$(INSTALL) -m 0644 $(@D)/out/Release/locales/en-US.pak $(TARGET_DIR)/usr/lib/chromium/locales/
	ln -sf ../lib/chromium/chromium $(TARGET_DIR)/usr/bin/chromium
	$(INSTALL) -D -m 0755 $(CHROMIUM_PKGDIR)/chromium-kiosk \
		$(TARGET_DIR)/usr/libexec/tpmdd/chromium-kiosk
	$(INSTALL) -D -m 0644 $(CHROMIUM_PKGDIR)/weston.ini \
		$(TARGET_DIR)/usr/share/tpmdd-chromium/weston.ini
endef

define CHROMIUM_INSTALL_INIT_SYSTEMD
	$(INSTALL) -D -m 0644 $(CHROMIUM_PKGDIR)/tpmdd-chromium.pam \
		$(TARGET_DIR)/etc/pam.d/tpmdd-chromium
	$(INSTALL) -D -m 0644 $(CHROMIUM_PKGDIR)/tpmdd-chromium.service \
		$(TARGET_DIR)/usr/lib/systemd/system/tpmdd-chromium.service
	$(INSTALL) -d $(TARGET_DIR)/etc/systemd/system/multi-user.target.wants
	ln -sf /usr/lib/systemd/system/tpmdd-chromium.service \
		$(TARGET_DIR)/etc/systemd/system/multi-user.target.wants/tpmdd-chromium.service
	ln -sf /dev/null $(TARGET_DIR)/etc/systemd/system/getty@tty1.service
endef

$(eval $(generic-package))
