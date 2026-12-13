#!/usr/bin/env bash
# Shared helpers for the menus in this folder. Source it:   . "$(dirname "$0")/lib.sh"
#
#   menu PROMPT [fuzzel args...]   pick one line from stdin with the shared look (menus/fuzzel.ini); prints the
#                                  chosen line (or the column chosen by --accept-nth). Returns Fuzzel’s exit status.
#   menu_running                   true while another menu is open (each menu toggles: a second press closes it)
#
# Rows: put a glyph (Maple Mono NF / Font Awesome) first, then two spaces, then the label. Keep labels short,
# sentence case, no trailing punctuation. Right-aligned values are padded with `row` below.
set -u

MENU_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fuzzel/menus"
MENU_VALUE_COLUMN=49  # Leave room for Fuzzel's text inset at width=46.

menu_running() { pgrep -x fuzzel >/dev/null; }

menu() {
    local prompt=$1; shift
    fuzzel --dmenu --config "$MENU_DIR/fuzzel.ini" --prompt "$prompt  " "$@"
}

# row GLYPH LABEL [VALUE]  ->  " <glyph>  <label> ........ <value>" padded to the menu width.
row() {
    local glyph=$1 label=$2 value=${3:-}
    local left="$glyph  $label"
    if [[ -z $value ]]; then
        printf '%s\n' "$left"
        return
    fi
    local pad=$(( MENU_VALUE_COLUMN - ${#left} - ${#value} ))
    (( pad < 2 )) && pad=2
    printf '%s%*s%s\n' "$left" "$pad" '' "$value"
}
