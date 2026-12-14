################################################################################
#
# tpmdd-test
#
################################################################################

TPMDD_TEST_VERSION = 1.0
TPMDD_TEST_SITE = $(TPMDD_TEST_PKGDIR)/files
TPMDD_TEST_SITE_METHOD = local
TPMDD_TEST_LICENSE = GPL-2.0-or-later
TPMDD_TEST_SCRIPTS = tpmdd_kselftest.sh tpmdd_trusted.sh

define TPMDD_TEST_INSTALL_TARGET_CMDS
	$(foreach script,$(TPMDD_TEST_SCRIPTS),
		$(INSTALL) -D -m 0755 $(@D)/$(script) \
			$(TARGET_DIR)/usr/bin/$(script)
	)
endef

$(eval $(generic-package))
