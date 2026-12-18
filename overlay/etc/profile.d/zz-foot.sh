#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later

# Leave getty in charge of login and keep serial and remote shells in text mode.
if [ -t 0 ] && [ "$(tty)" = /dev/tty1 ] && [ "$(id -un)" = jarkko ]; then
  export LANG=en_US.UTF-8 LIBSEAT_BACKEND=logind XDG_SESSION_TYPE=wayland
  exec /usr/bin/weston --backend=drm --renderer=pixman --idle-time=0 \
    --shell=kiosk-shell.so -- /usr/bin/foot --fullscreen
fi
