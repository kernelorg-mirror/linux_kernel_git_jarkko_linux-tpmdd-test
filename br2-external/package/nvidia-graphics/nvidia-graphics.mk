# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) Opinsys Oy 2026
# Copyright (C) 2026 Jarkko Sakkinen <jarkko@kernel.org>

NVIDIA_GRAPHICS_VERSION = 620.73.04
NVIDIA_GRAPHICS_SITE = https://$(if $(BR2_x86_64),us.)download.nvidia.com/XFree86/Linux-$(ARCH)/$(NVIDIA_GRAPHICS_VERSION)
NVIDIA_GRAPHICS_SOURCE = NVIDIA-Linux-$(ARCH)-$(NVIDIA_GRAPHICS_VERSION).run
NVIDIA_GRAPHICS_MODULE_SOURCE = open-gpu-kernel-modules-$(NVIDIA_GRAPHICS_VERSION).tar.gz
NVIDIA_GRAPHICS_EXTRA_DOWNLOADS = \
	$(call github,NVIDIA,open-gpu-kernel-modules,$(NVIDIA_GRAPHICS_VERSION))/$(NVIDIA_GRAPHICS_MODULE_SOURCE)
NVIDIA_GRAPHICS_LICENSE = NVIDIA Software License, MIT/GPL-2.0
NVIDIA_GRAPHICS_LICENSE_FILES = LICENSE kernel-open-src/COPYING
NVIDIA_GRAPHICS_REDISTRIBUTE = NO
NVIDIA_GRAPHICS_DEPENDENCIES = linux libglvnd mesa3d wayland

ifeq ($(BR2_LINUX_KERNEL_NEEDS_HOST_PAHOLE),y)
NVIDIA_GRAPHICS_DEPENDENCIES += host-pahole
endif

NVIDIA_GRAPHICS_MODULES = nvidia nvidia-modeset nvidia-drm
NVIDIA_GRAPHICS_LIBS = \
	libGLX_nvidia.so.$(NVIDIA_GRAPHICS_VERSION) \
	libEGL_nvidia.so.$(NVIDIA_GRAPHICS_VERSION) \
	libGLESv1_CM_nvidia.so.$(NVIDIA_GRAPHICS_VERSION) \
	libGLESv2_nvidia.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-egl-gbm.so.1.1.3 \
	libnvidia-egl-wayland.so.1.1.20 \
	libnvidia-egl-wayland2.so.1.0.2 \
	libnvidia-egl-xcb.so.1.0.6 \
	libnvidia-egl-xlib.so.1.0.6 \
	libnvidia-eglcore.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-glcore.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-glsi.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-glvkspirv.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-gpucomp.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-rtcore.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-tls.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-allocator.so.$(NVIDIA_GRAPHICS_VERSION) \
	libnvidia-cfg.so.$(NVIDIA_GRAPHICS_VERSION)

ifeq ($(BR2_aarch64),y)
NVIDIA_GRAPHICS_LIBS += libnvidia-rmapi-tegra.so.$(NVIDIA_GRAPHICS_VERSION)
endif

define NVIDIA_GRAPHICS_EXTRACT_CMDS
	$(SHELL) $(NVIDIA_GRAPHICS_DL_DIR)/$(NVIDIA_GRAPHICS_SOURCE) \
		--extract-only --target $(@D)/driver
	mv $(@D)/driver/LICENSE $(@D)/LICENSE
	mkdir -p $(@D)/kernel-open-src
	$(call suitable-extractor,$(NVIDIA_GRAPHICS_MODULE_SOURCE)) \
		$(NVIDIA_GRAPHICS_DL_DIR)/$(NVIDIA_GRAPHICS_MODULE_SOURCE) | \
		$(TAR) -C $(@D)/kernel-open-src --strip-components=1 $(TAR_OPTIONS) -
endef

NVIDIA_GRAPHICS_MAKE = $(LINUX_MAKE_ENV) env -u LDFLAGS \
	$(BR2_MAKE) -C $(@D)/kernel-open-src $(LINUX_MAKE_FLAGS) \
	SYSSRC=$(LINUX_DIR) SYSOUT=$(LINUX_DIR) \
	ARCH=$(if $(BR2_aarch64),arm64,x86_64) TARGET_ARCH=$(ARCH) \
	CC="$(TARGET_CC)" CXX="$(TARGET_CXX)" LD="$(TARGET_LD)" \
	AR="$(TARGET_AR)" OBJCOPY="$(TARGET_OBJCOPY)" OBJDUMP="$(TARGET_OBJDUMP)" \
	NV_KERNEL_MODULES="$(NVIDIA_GRAPHICS_MODULES)"

define NVIDIA_GRAPHICS_BUILD_CMDS
	$(NVIDIA_GRAPHICS_MAKE) modules
endef

define NVIDIA_GRAPHICS_INSTALL_TARGET_CMDS
	$(NVIDIA_GRAPHICS_MAKE) INSTALL_MOD_DIR=extra/nvidia modules_install
	$(INSTALL) -D -m 0644 -t $(TARGET_DIR)/usr/lib/firmware/nvidia/$(NVIDIA_GRAPHICS_VERSION) \
		$(@D)/driver/firmware/*.bin
	$(INSTALL) -D -m 0755 $(@D)/driver/nvidia-modprobe $(TARGET_DIR)/usr/bin/nvidia-modprobe
	$(INSTALL) -D -m 0644 $(NVIDIA_GRAPHICS_PKGDIR)/70-nvidia.rules \
		$(TARGET_DIR)/usr/lib/udev/rules.d/70-nvidia.rules
	set -e; for lib in $(NVIDIA_GRAPHICS_LIBS); do \
		$(INSTALL) -m 0644 $(@D)/driver/$$lib $(TARGET_DIR)/usr/lib/; \
		soname=$$($(TARGET_READELF) -d $(@D)/driver/$$lib | \
			sed -n 's/.*(SONAME).*\[\(.*\)\]/\1/p'); \
		if [ -n "$$soname" ] && [ "$$soname" != "$$lib" ]; then \
			ln -sf "$$lib" $(TARGET_DIR)/usr/lib/"$$soname"; \
		fi; \
	done
	mkdir -p $(TARGET_DIR)/usr/lib/gbm
	ln -sf ../libnvidia-allocator.so.1 $(TARGET_DIR)/usr/lib/gbm/nvidia-drm_gbm.so
	$(INSTALL) -D -m 0644 -t $(TARGET_DIR)/usr/share/glvnd/egl_vendor.d \
		$(@D)/driver/10_nvidia.json
	$(INSTALL) -D -m 0644 -t $(TARGET_DIR)/usr/share/egl/egl_external_platform.d \
		$(@D)/driver/09_nvidia_wayland2.json $(@D)/driver/10_nvidia_wayland.json \
		$(@D)/driver/15_nvidia_gbm.json $(@D)/driver/20_nvidia_xcb.json \
		$(@D)/driver/20_nvidia_xlib.json
	$(INSTALL) -D -m 0644 -t $(TARGET_DIR)/usr/share/vulkan/icd.d \
		$(@D)/driver/nvidia_icd.json
	$(INSTALL) -D -m 0644 $(NVIDIA_GRAPHICS_PKGDIR)/dracut.conf \
		$(TARGET_DIR)/etc/dracut.conf.d/40-nvidia.conf
	mkdir -p $(TARGET_DIR)/etc/modprobe.d
	printf '%s\n' 'blacklist nouveau' 'softdep nvidia post: nvidia-drm' \
		'options nvidia-drm modeset=1$(if $(BR2_x86_64), fbdev=1)' \
		> $(TARGET_DIR)/etc/modprobe.d/nvidia.conf
endef

$(eval $(generic-package))
