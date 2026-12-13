#!/usr/bin/env bash
# App menu (Super+Space): all applications, searchable from the top.

. "$(dirname "$0")/lib.sh"

if menu_running; then
    pkill -x fuzzel
    exit 0
fi

exec fuzzel \
    --config "$MENU_DIR/fuzzel.ini" \
    --prompt "Apps  " \
    --lines 12
