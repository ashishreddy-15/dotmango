#!/usr/bin/env bash
cfg="${XDG_CACHE_HOME:-$HOME/.cache}/dotmango/theme/swaylock.conf"
if [[ -f $cfg ]]; then
    exec swaylock "$@" -C "$cfg"
fi
exec swaylock "$@" -c 111111
