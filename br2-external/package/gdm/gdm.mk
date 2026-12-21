# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) Opinsys Oy 2026
# Copyright (C) 2026 Jarkko Sakkinen <jarkko@kernel.org>

GDM_VERSION_MAJOR = 50
GDM_VERSION = $(GDM_VERSION_MAJOR).3
GDM_SOURCE = gdm-$(GDM_VERSION).tar.xz
GDM_SITE = https://download.gnome.org/sources/gdm/$(GDM_VERSION_MAJOR)
GDM_LICENSE = GPL-2.0+
GDM_LICENSE_FILES = COPYING
GDM_INSTALL_STAGING = YES
GDM_DEPENDENCIES = \
	host-pkgconf \
	host-dconf \
	accountsservice \
	dbus \
	dconf \
	gnome-session \
	gnome-shell \
	libglib2 \
	linux-pam \
	systemd

GDM_CONF_OPTS = \
	-Dc_std=gnu11 \
	-Dsystemd-journal=true \
	-Dsystemdsystemunitdir=/usr/lib/systemd/system \
	-Dsystemduserunitdir=/usr/lib/systemd/user \
	-Dpam-mod-dir=/usr/lib/security \
	-Drun-dir=/run/gdm \
	-Dlog-dir=/var/log/gdm \
	-Dprofiling=false \
	-Dx11-support=false \
	-Dgdm-xsession=false \
	-Dplymouth=disabled

define GDM_USERS
	gdm 42 gdm 42 * /var/lib/gdm /sbin/nologin video,input,render GNOME Display Manager
endef

$(eval $(meson-package))
