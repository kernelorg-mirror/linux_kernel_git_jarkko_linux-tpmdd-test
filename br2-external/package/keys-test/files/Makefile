# SPDX-License-Identifier: GPL-2.0-or-later

OUTPUT ?= .output
PROBE ?= $(OUTPUT)/probe.so
CC ?= $(CROSS_COMPILE)gcc
CLANG ?= clang
BPFTOOL ?= bpftool
BPF_TARGET ?= bpfel
PKG_CONFIG ?= pkg-config
VMLINUX_BTF ?= /sys/kernel/btf/vmlinux

CFLAGS ?= -O2 -g
PKG_CFLAGS := $(shell $(PKG_CONFIG) --cflags libbpf)
PKG_LIBS := $(shell $(PKG_CONFIG) --libs libbpf)
BPF_INCDIR := $(shell $(PKG_CONFIG) --variable=includedir libbpf)
BPF_CFLAGS := $(if $(BPF_INCDIR),-isystem $(BPF_INCDIR)) $(PKG_CFLAGS)

ALL_CPPFLAGS = -I$(OUTPUT) $(CPPFLAGS) $(PKG_CFLAGS)
ALL_CFLAGS = $(CFLAGS) -Wall -Wextra -Werror -fPIC

.PHONY: all clean help
.DELETE_ON_ERROR:
all: $(PROBE)

$(OUTPUT):
	mkdir -p $@

$(OUTPUT)/vmlinux.h: $(VMLINUX_BTF) | $(OUTPUT)
	$(BPFTOOL) btf dump file $< format c > $@.tmp
	mv $@.tmp $@

$(OUTPUT)/probe.bpf.o: probe.bpf.c keys_test.h $(OUTPUT)/vmlinux.h
	$(CLANG) -target $(BPF_TARGET) -mcpu=v3 -O2 -g -Wall -Werror \
		-fms-extensions -Wno-microsoft-anon-tag \
		-I$(OUTPUT) $(BPF_CFLAGS) -c $< -o $@

$(OUTPUT)/probe.skel.h: $(OUTPUT)/probe.bpf.o
	$(BPFTOOL) gen skeleton $< > $@.tmp
	mv $@.tmp $@

$(PROBE): probe.c keys_test.h $(OUTPUT)/probe.skel.h
	$(CC) $(ALL_CPPFLAGS) $(ALL_CFLAGS) -shared $(LDFLAGS) $< $(LDLIBS) $(PKG_LIBS) -o $@

help:
	@echo 'make [CC=...] [PKG_CONFIG=...] [BPFTOOL=...] [VMLINUX_BTF=...]'
	@echo 'Use a separate OUTPUT directory for each target architecture.'

clean:
	rm -f $(PROBE) src/keys_test/probe.so $(OUTPUT)/*.o $(OUTPUT)/probe.skel.h \
		$(OUTPUT)/probe.skel.h.tmp $(OUTPUT)/vmlinux.h \
		$(OUTPUT)/vmlinux.h.tmp
