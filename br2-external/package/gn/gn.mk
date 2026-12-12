# SPDX-License-Identifier: GPL-2.0-or-later

GN_VERSION = 4df39f484f1f49f5c7f6264adc88d27811cb7b00
GN_SITE = https://gn.googlesource.com/gn/+archive
GN_SOURCE = $(GN_VERSION).tar.gz
GN_STRIP_COMPONENTS = 0
GN_LICENSE = BSD-3-Clause
GN_LICENSE_FILES = LICENSE
HOST_GN_DEPENDENCIES = host-ninja host-python3

define HOST_GN_BUILD_CMDS
	cd $(@D) && $(HOST_MAKE_ENV) $(HOST_CONFIGURE_OPTS) LD="$(HOSTCXX)" \
		$(HOST_DIR)/bin/python3 build/gen.py --no-last-commit-position
	$(HOST_MAKE_ENV) $(HOST_DIR)/bin/ninja -C $(@D)/out -j $(PARALLEL_JOBS) gn
endef

define HOST_GN_INSTALL_CMDS
	$(INSTALL) -D -m 0755 $(@D)/out/gn $(HOST_DIR)/bin/gn
endef

$(eval $(host-generic-package))
