# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2024-2026 Jarkko Sakkinen <jarkko@kernel.org>
# Copyright (C) Opinsys Oy 2026

ifeq ($(BR2_PACKAGE_GNOME_SHELL),y)
# The initial cache predates librsvg's SVG loader.
TARGET_FINALIZE_HOOKS += GDK_PIXBUF_UPDATE_CACHE
endif

include $(sort $(wildcard $(BR2_EXTERNAL_TPMDD_PATH)/package/*/*.mk))
