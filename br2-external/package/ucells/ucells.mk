# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) Opinsys Oy 2026

UCELLS_VERSION = 4a7e1a9e98146454865264d033f0c50cd85b83ab
UCELLS_SITE = https://git.kernel.org/pub/scm/linux/kernel/git/jarkko/ucells.git
UCELLS_SITE_METHOD = git
UCELLS_LICENSE = GPL-2.0-only
UCELLS_LICENSE_FILES = LICENSE
UCELLS_DEPENDENCIES = host-bpftool host-pkgconf libbpf linux-tools
UCELLS_MAKE_OPTS = \
	CC="$(TARGET_CC)" \
	CFLAGS="$(TARGET_CFLAGS)" \
	LDFLAGS="$(TARGET_LDFLAGS)" \
	PKG_CONFIG="$(PKG_CONFIG_HOST_BINARY)" \
	BPFTOOL="$(HOST_DIR)/sbin/bpftool" \
	UAPI_DIR="$(LINUX_DIR)/usr/include"

define UCELLS_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) $(UCELLS_MAKE_OPTS)
endef

define UCELLS_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/build/ucells $(TARGET_DIR)/usr/bin/ucells
endef

$(eval $(generic-package))
