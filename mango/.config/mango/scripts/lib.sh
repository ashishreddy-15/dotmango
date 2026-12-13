#!/usr/bin/env bash
set -u

SESSION_SCRIPTS="${XDG_CONFIG_HOME:-$HOME/.config}/mango/scripts"
# Preserve the state directory used by existing sessions.
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/waybar"

notify() { notify-send -a "${MENU_APP:-Menu}" -h "string:x-canonical-private-synchronous:${MENU_APP:-menu}" "$@"; }

state_get() { cat "$STATE_DIR/$1" 2>/dev/null || printf '%s' "${2:-}"; }
state_set() { mkdir -p "$STATE_DIR" && printf '%s' "$2" > "$STATE_DIR/$1"; }

bar_refresh() { pkill -RTMIN+"$1" -x waybar 2>/dev/null || true; }
