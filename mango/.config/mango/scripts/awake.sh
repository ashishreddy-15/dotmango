#!/usr/bin/env bash
# Keep-awake controller and waybar custom/awake module.
# Usage: awake.sh on|off|toggle|status|json
. "$(dirname "$0")/lib.sh"

get_status() {
    state_get awake off
}

turn_on() {
    pkill -x swayidle 2>/dev/null || true
    state_set awake on
    bar_refresh 9
}

turn_off() {
    state_set awake off
    if ! pgrep -x swayidle >/dev/null; then
        setsid -f "$SESSION_SCRIPTS/idle.sh" >/dev/null 2>&1 </dev/null
    fi
    bar_refresh 9
}

case "${1:-status}" in
    on)     turn_on ;;
    off)    turn_off ;;
    toggle)
        if [[ "$(get_status)" == "on" ]]; then
            turn_off
        else
            turn_on
        fi
        ;;
    status)
        get_status
        printf '\n'
        ;;
    json)
        if [[ "$(get_status)" == "on" ]]; then
            printf '{"text": "%s", "tooltip": "Keep awake is on (click: off)", "class": "on"}\n' $'\uf0f4'
        else
            echo '{"text": ""}'
        fi
        ;;
    *)
        printf 'Usage: %s on|off|toggle|status|json\n' "$0" >&2
        exit 1
        ;;
esac
