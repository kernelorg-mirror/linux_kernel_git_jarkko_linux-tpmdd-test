################################################################################
#
# keys-test
#
################################################################################

KEYS_TEST_VERSION = 1.0
KEYS_TEST_SITE = $(KEYS_TEST_PKGDIR)/files
KEYS_TEST_SITE_METHOD = local
KEYS_TEST_OVERRIDE_SRCDIR_RSYNC_EXCLUSIONS = \
	--exclude=/.venv --exclude=/dist --exclude=/.output --exclude=probe.so
KEYS_TEST_LICENSE = GPL-2.0-or-later
KEYS_TEST_SETUP_TYPE = hatch
KEYS_TEST_DEPENDENCIES = \
	host-bpftool \
	host-pkgconf \
	keyutils \
	libbpf \
	linux

KEYS_TEST_ENV = \
	BPFTOOL="$(HOST_DIR)/sbin/bpftool" \
	BPF_TARGET="$(if $(filter BIG,$(call qstrip,$(BR2_ENDIAN))),bpfeb,bpfel)" \
	VMLINUX_BTF="$(LINUX_DIR)/vmlinux"

define KEYS_TEST_LINUX_CONFIG_FIXUPS
	$(call KCONFIG_ENABLE_OPT,CONFIG_BPF)
	$(call KCONFIG_ENABLE_OPT,CONFIG_BPF_SYSCALL)
	$(call KCONFIG_ENABLE_OPT,CONFIG_BPF_JIT)
	$(call KCONFIG_ENABLE_OPT,CONFIG_BPF_EVENTS)
	$(call KCONFIG_DISABLE_OPT,CONFIG_DEBUG_INFO_NONE)
	$(call KCONFIG_ENABLE_OPT,CONFIG_DEBUG_INFO_DWARF5)
	$(call KCONFIG_ENABLE_OPT,CONFIG_DEBUG_INFO_BTF)
	$(call KCONFIG_ENABLE_OPT,CONFIG_PERF_EVENTS)
	$(call KCONFIG_ENABLE_OPT,CONFIG_FTRACE)
	$(call KCONFIG_ENABLE_OPT,CONFIG_KPROBES)
	$(call KCONFIG_ENABLE_OPT,CONFIG_KPROBE_EVENTS)
	$(call KCONFIG_ENABLE_OPT,CONFIG_PROC_FS)
	$(call KCONFIG_ENABLE_OPT,CONFIG_KEYS)
endef

$(eval $(python-package))
