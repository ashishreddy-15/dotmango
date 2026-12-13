#!/usr/bin/env bash
set -u
export XDG_CURRENT_DESKTOP=mango XDG_SESSION_TYPE=wayland
dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE ${DISPLAY:+DISPLAY} ||
    logger -t dotmango 'Could not import the Wayland session environment'

/usr/lib/mate-polkit/polkit-mate-authentication-agent-1 &
scripts="${XDG_CONFIG_HOME:-$HOME/.config}/mango/scripts"
. "$scripts/lib.sh"
# Waybar reads the keep-awake state when it starts.
state_set awake off
waybar &
python3 "$scripts/notification-placement.py" &
"$scripts/clipd.sh" &
"$scripts/nightlight.sh" restore &
exec "$scripts/idle.sh"
