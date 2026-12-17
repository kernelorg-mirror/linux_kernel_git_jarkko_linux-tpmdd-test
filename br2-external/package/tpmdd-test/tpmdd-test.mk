################################################################################
#
# tpmdd-test
#
################################################################################

TPMDD_TEST_VERSION = 1.0
TPMDD_TEST_SITE = $(TPMDD_TEST_PKGDIR)/files
TPMDD_TEST_SITE_METHOD = local
TPMDD_TEST_LICENSE = GPL-2.0-or-later

define TPMDD_TEST_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(STAGING_DIR)/sbin/ldconfig $(TARGET_DIR)/sbin/ldconfig
	$(INSTALL) -D -m 0755 $(@D)/tpmdd_test.sh $(TARGET_DIR)/usr/bin/tpmdd_test.sh
endef

$(eval $(generic-package))
