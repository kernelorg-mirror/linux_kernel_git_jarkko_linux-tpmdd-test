# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>

# Build system
SHELL := bash
.ONESHELL:
.SHELLFLAGS := -euo pipefail -c

.DEFAULT_GOAL := help

include br2-sdk/Makefile

# Board settings
TPMDD_VERSION			:= 1
ifneq ($(origin TPMDD_WAYLAND),undefined)
$(error TPMDD_WAYLAND was replaced by TPMDD_GNOME)
endif
TPMDD_GNOME			?= 0
ifeq ($(TPMDD_GNOME),0)
override TPMDD_VARIANT		:= core
else ifeq ($(TPMDD_GNOME),1)
override TPMDD_VARIANT		:= gnome
else
$(error TPMDD_GNOME must be 0 or 1)
endif
export TPMDD_TARGET_IMGREF	?= quay.io/tpmdd/$(TPMDD_VARIANT):latest

# Directories
OUTPUT_DIR_ABS			:= $(abspath $(OUTPUT_DIR))
TPMDD_OVERLAY			?= overlay
TPMDD_OVERLAY_DIR		:= $(abspath $(TPMDD_OVERLAY))
ifeq ($(wildcard $(TPMDD_OVERLAY_DIR)/.),)
$(error TPMDD_OVERLAY=$(TPMDD_OVERLAY) is not a directory)
endif
board_output			:= $(TPMDD_BOARD)$(if $(filter gnome,$(TPMDD_VARIANT)),-gnome)
BOARD_DIR			:= $(OUTPUT_DIR_ABS)/$(board_output)
STAMP_DIR			:= $(BOARD_DIR)/stamp

# Board-specific Buildroot tree
BUILDROOT_PATCH			:= $(CURDIR)/buildroot.patch
BUILDROOT_PATCH_KEY		:= $(firstword $(shell sha256sum -- "$(BUILDROOT_PATCH)"))
BUILDROOT_SRC_DIR		:= $(BOARD_DIR)/src/$(BUILDROOT_HASH)/buildroot-$(BUILDROOT_VERSION)
BUILDROOT_PATCH_LOCK		:= $(OUTPUT_DIR_ABS)/.locks/$(board_output).patch
BUILDROOT_PATCH_STAMP		:= $(STAMP_DIR)/$(BUILDROOT_VERSION)/$(BUILDROOT_HASH)/$(BUILDROOT_PATCH_KEY)/patch

# Board toolchain selection
override BOARDS			:= $(patsubst configs/%_defconfig,%,$(wildcard configs/*_defconfig))
ifdef TPMDD_BOARD
ifneq ($(firstword $(filter $(BOARDS),$(TPMDD_BOARD))),$(TPMDD_BOARD))
$(error unknown TPMDD_BOARD=$(TPMDD_BOARD); see `make list`)
endif
board_config := $(file < configs/$(TPMDD_BOARD)_defconfig)
ifneq ($(filter BR2_x86_64=y,$(board_config)),)
SDK_ARCH := x86_64
else ifneq ($(filter BR2_aarch64=y BR2_TOOLCHAIN_EXTERNAL_CUSTOM_PREFIX="aarch64-%,$(board_config)),)
SDK_ARCH := aarch64
else
SDK_ARCH :=
endif
ifeq ($(SDK_ARCH),)
$(error configs/$(TPMDD_BOARD)_defconfig must select BR2_x86_64 or BR2_aarch64)
endif
TPMDD_ARCH := $(if $(filter x86_64,$(SDK_ARCH)),x64,arm64)
else
SDK_ARCH :=
TPMDD_ARCH :=
endif

IMAGE_EXT			:= $(if $(filter arm64,$(TPMDD_ARCH)),img,iso)

export TPMDD_BOARD BOARD_DIR TPMDD_ARCH TPMDD_VERSION TPMDD_OVERLAY_DIR
export TPMDD_GNOME TPMDD_VARIANT
export TPMDD_TARGET_ARCH := $(SDK_ARCH)
export BUILDROOT_SRC_DIR BUILDROOT_PATCH BUILDROOT_PATCH_STAMP BUILDROOT_PATCH_LOCK

# Require a build artifact, erroring with a build hint if missing.
define require_artifact
  @if [ ! -f "$(1)" ]; then
    echo "error: $(1) not found; run: make build TPMDD_BOARD=$(TPMDD_BOARD) TPMDD_GNOME=$(TPMDD_GNOME) TPMDD_COSIGN_KEY_CMD=" >&2
    exit 2
  fi
endef

override board_targets := configure build flatpak-update publish burn ssh
.PHONY: default help list $(board_targets) clean lint

help: ## Show this help
	@awk -F ':[^#]*## ?' '/^[a-z_-]+:[^#]*##/{printf "  make %-20s %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	printf '\n'
	printf '  %-29s %s\n' \
		'TPMDD_BOARD' '$(BOARDS)' \
		'TPMDD_GNOME' '0: Core (default), 1: GNOME' \
		'TPMDD_COSIGN_KEY_CMD' 'Signing key command; set empty for unsigned builds' \
		'TPMDD_PASSWORD_CMD' 'Signing passphrase command' \
		'TPMDD_PASSWORD_ALLOW_EMPTY' '1: allow an empty signing passphrase' \
		'TPMDD_TARGET_IMGREF' "$${TPMDD_TARGET_IMGREF}"

default: help

ifneq ($(filter $(board_targets),$(MAKECMDGOALS)),)
  ifndef TPMDD_BOARD
    $(error TPMDD_BOARD is required, e.g.: TPMDD_BOARD=tpmdd_x64)
  endif
endif

ifneq ($(filter configure build,$(MAKECMDGOALS)),)
  ifeq ($(BUILDROOT_PATCH_KEY),)
    $(error cannot hash $(BUILDROOT_PATCH))
  endif
endif

ifneq ($(filter build,$(MAKECMDGOALS)),)
ifeq ($(origin TPMDD_COSIGN_KEY_CMD),undefined)
$(error TPMDD_COSIGN_KEY_CMD is required; set it empty for an unsigned build)
endif
# Leave shell expansions in the signing commands for Bash, not Make.
override TPMDD_COSIGN_KEY_CMD := $(value TPMDD_COSIGN_KEY_CMD)
override TPMDD_PASSWORD_CMD := $(value TPMDD_PASSWORD_CMD)
export TPMDD_COSIGN_KEY_CMD TPMDD_PASSWORD_CMD
endif

list: ## List available defconfigs
	@printf '%s\n' $(BOARDS)

configure: ## Apply the configuration for TPMDD_BOARD
build: ## Build the OCI archive and live image for TPMDD_BOARD (TPMDD_FORCE=1 to rebuild)
configure build: $(BUILDROOT_TARBALL) $(SDK_ROOT)configs/$(SDK_ARCH)_defconfig
	@SDK_INSTALL_DIR=$$(env -u TPMDD_COSIGN_KEY_CMD -u TPMDD_PASSWORD_CMD "$(SDK_BUILD)" "$(SDK_ARCH)")
	export SDK_INSTALL_DIR
	./scripts/buildroot-board.sh "$@"

flatpak-update: ## Refresh the Flatpak snapshot for TPMDD_BOARD (TPMDD_GNOME=1)
	@if [[ "$(TPMDD_GNOME)" != 1 ]]; then
		echo 'flatpak-update requires TPMDD_GNOME=1' >&2
		exit 1
	fi
	./scripts/flatpak-update.sh

publish: ## Verify and push an existing signed image for TPMDD_BOARD
	@./scripts/image-publish.sh

ssh: ## Open an SSH session to TPMDD_BOARD
	$(call require_artifact,$(BOARD_DIR)/images/ssh_config)
	exec ssh -F "$(BOARD_DIR)/images/ssh_config" tpmdd.local

burn: ## Write existing image to TPMDD_DEVICE (does not build)
	$(call require_artifact,$(BOARD_DIR)/images/$(TPMDD_BOARD).$(IMAGE_EXT))
	./scripts/burn.sh "$(BOARD_DIR)/images/$(TPMDD_BOARD).$(IMAGE_EXT)" "$(TPMDD_DEVICE)"

clean: ## Remove build artifacts
	@output="$(OUTPUT_DIR_ABS)"
	if [[ -d "$$output" ]]; then
		workspace=$$(pwd -P)
		target=$$(cd -- "$$output" && pwd -P)
		if [[ "$$target" == / || "$$workspace/" == "$$target/"* ]]; then
			echo 'Refusing to remove the workspace or a parent directory' >&2
			exit 1
		fi
	fi
	rm -rf -- "$${output:?OUTPUT_DIR is empty}"

lint: ## Run linters
	./scripts/lint.sh
