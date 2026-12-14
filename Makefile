# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

# Make is the single build language: this orchestrator and Buildroot. Run
# `make` for targets, or `make list` for available defconfigs.

# Build system
SHELL := bash
.ONESHELL:
.SHELLFLAGS := -euo pipefail -c

# Versions
TPMDD_VERSION			?= 2026.11
SOURCE_DATE_EPOCH		?= 1735689600
CHROMIUM			?= 0
ifneq ($(CHROMIUM),0)
ifneq ($(CHROMIUM),1)
$(error CHROMIUM must be 0 or 1)
endif
endif

# Directories
OUTPUT_DIR			?= build
OUTPUT_DIR_ABS			:= $(abspath $(OUTPUT_DIR))
OVERLAY				?= overlay
TPMDD_OVERLAY_DIR		:= $(abspath $(OVERLAY))
ifeq ($(wildcard $(TPMDD_OVERLAY_DIR)/.),)
$(error OVERLAY=$(OVERLAY) is not a directory)
endif
BOARD_DIR			:= $(abspath $(OUTPUT_DIR)/$(BOARD)$(if $(filter 1,$(CHROMIUM)),-chromium))
CACHE_DIR			:= $(HOME)/.cache/tpmdd
DOWNLOAD_DIR			:= $(CACHE_DIR)/download
CCACHE_DIR			:= $(CACHE_DIR)/ccache
STAMP_DIR			:= $(BOARD_DIR)/stamp

# Buildroot
BUILDROOT_JOBS			?= 8
BUILDROOT_VERSION		?= 2026.11
BUILDROOT_HASH			?= 55ca95e9c864403ebd87e346110a68d8c079644e9922cd886872674e4797d616
BUILDROOT_URL			?= https://buildroot.org/downloads/buildroot-$(BUILDROOT_VERSION).tar.xz
BUILDROOT_DL_DIR		:= $(DOWNLOAD_DIR)/buildroot
BUILDROOT_TARBALL		:= $(BUILDROOT_DL_DIR)/source/$(BUILDROOT_HASH)/buildroot-$(BUILDROOT_VERSION).tar.xz
BUILDROOT_PATCH			:= $(CURDIR)/buildroot.patch
BUILDROOT_PATCH_KEY		:= $(shell sha256sum $(BUILDROOT_PATCH) | cut -d' ' -f1)
BUILDROOT_SRC_DIR		:= $(BOARD_DIR)/src/$(BUILDROOT_HASH)/buildroot-$(BUILDROOT_VERSION)
BUILDROOT_PATCH_LOCK		:= $(OUTPUT_DIR_ABS)/.locks/$(BOARD).patch
BUILDROOT_PATCH_STAMP		:= $(STAMP_DIR)/$(BUILDROOT_VERSION)/$(BUILDROOT_HASH)/$(BUILDROOT_PATCH_KEY)/patch

# SDK
SDK_CACHE_DIR			?= $(HOME)/.cache/buildroot-sdk
SDK_HOST_CFLAGS			?= -O2
SDK_BUILDER_ID			?=
SDK_DIR				:= $(OUTPUT_DIR_ABS)/sdk
SDK_ARCHS			:= $(patsubst sdk/%_defconfig,%,$(wildcard sdk/*_defconfig))
BOARDS				:= $(patsubst configs/%_defconfig,%,$(wildcard configs/*_defconfig))
ifdef BOARD
ifeq ($(wildcard configs/$(BOARD)_defconfig),)
$(error unknown BOARD=$(BOARD); see `make list`)
endif
SDK_ARCH := $(strip $(if $(filter BR2_x86_64=y,$(file < configs/$(BOARD)_defconfig)),x86_64,\
	$(if $(filter BR2_aarch64=y BR2_TOOLCHAIN_EXTERNAL_CUSTOM_PREFIX="aarch64-%,$(file < configs/$(BOARD)_defconfig)),aarch64)))
ifeq ($(SDK_ARCH),)
$(error configs/$(BOARD)_defconfig must select BR2_x86_64 or BR2_aarch64)
endif
TPMDD_ARCH := $(if $(filter x86_64,$(SDK_ARCH)),amd64,arm64)
else
SDK_ARCH :=
TPMDD_ARCH :=
endif

IMAGE_EXT			:= $(if $(filter arm64,$(TPMDD_ARCH)),img,iso)

export BOARD BOARD_DIR CHROMIUM TPMDD_ARCH TPMDD_VERSION TPMDD_OVERLAY_DIR
export SOURCE_DATE_EPOCH
export BUILDROOT_JOBS BUILDROOT_SRC_DIR BUILDROOT_DL_DIR
export BUILDROOT_TARBALL BUILDROOT_HASH BUILDROOT_PATCH
export BUILDROOT_PATCH_STAMP BUILDROOT_PATCH_LOCK
export BUILDROOT_VERSION CCACHE_DIR
export SDK_CACHE_DIR SDK_HOST_CFLAGS SDK_BUILDER_ID SDK_DIR

# Require a build artifact, erroring with a build hint if missing.
define require_artifact
  @if [ ! -f "$(1)" ]; then
    echo "error: $(1) not found; run: make build BOARD=$(BOARD) CHROMIUM=$(CHROMIUM)" >&2
    exit 2
  fi
endef

.PHONY: default help list download sdk clean-sdk configure build burn ssh clean lint

help: ## Show this help
	@awk -F ':[^#]*## ?' '/^[a-z_-]+:[^#]*##/{printf "  make %-20s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

default: help

$(BUILDROOT_TARBALL):
	./scripts/download.sh "$(BUILDROOT_URL)" "$(BUILDROOT_HASH)" "$@"

ifneq ($(filter configure build burn ssh,$(MAKECMDGOALS)),)
  ifndef BOARD
    $(error BOARD is required, e.g.: make build BOARD=tpmdd_amd64)
  endif
endif

list: ## List available defconfigs
	@printf '%s\n' $(BOARDS)

download: $(BUILDROOT_TARBALL) ## Prime the download cache

.PHONY: $(addprefix sdk-,$(SDK_ARCHS))
$(addprefix sdk-,$(SDK_ARCHS)): sdk-%: $(BUILDROOT_TARBALL) sdk/%_defconfig
	@./scripts/buildroot-sdk.sh "$*"

sdk: $(addprefix sdk-,$(SDK_ARCHS)) ## Build and cache SDK toolchains

configure: ## Force <BOARD> configuration
build: ## Incrementally build <BOARD> (FORCE=1 to run again)
configure build: $(BUILDROOT_TARBALL) sdk/$(SDK_ARCH)_defconfig
	@SDK_INSTALL_DIR=$$(./scripts/buildroot-sdk.sh "$(SDK_ARCH)")
	export SDK_INSTALL_DIR
	./scripts/buildroot-board.sh "$@"

ssh: ## Open an SSH session to <BOARD>
	$(call require_artifact,$(BOARD_DIR)/images/ssh_config)
	exec ssh -F "$(BOARD_DIR)/images/ssh_config" tpmdd.local

burn: ## Write existing image to DEVICE (does not build)
	$(call require_artifact,$(BOARD_DIR)/images/$(BOARD).$(IMAGE_EXT))
	./scripts/burn.sh "$(BOARD_DIR)/images/$(BOARD).$(IMAGE_EXT)" "$(DEVICE)"

clean: ## Remove build artifacts
	rm -rf "$(abspath $(OUTPUT_DIR))"

clean-sdk: ## Remove workspace SDKs, keeping shared archives
	rm -rf "$(SDK_DIR)"

lint: ## Run linters
	./scripts/lint.sh
