#!/usr/bin/env bash
set -u

. "$(dirname "$0")/lib.sh"

MENU_APP="Nightlight"
BIN="${HOME}/.local/bin/nightlight-gamma"
PID_FILE="${XDG_RUNTIME_DIR:-/tmp}/nightlight-gamma.pid"
DEFAULT_KELVIN=4000
MIN_KELVIN=2500
MAX_KELVIN=6500

get_kelvin() {
    local k
    k=$(state_get kelvin "$DEFAULT_KELVIN")
    if ! [[ "$k" =~ ^[0-9]+$ ]]; then
        k=$DEFAULT_KELVIN
    fi
    (( k < MIN_KELVIN )) && k=$MIN_KELVIN
    (( k > MAX_KELVIN )) && k=$MAX_KELVIN
    printf '%s' "$k"
}

is_running() {
    local pid
    [[ -f "$PID_FILE" ]] || return 1
    pid=$(cat "$PID_FILE" 2>/dev/null) || return 1
    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    if kill -0 "$pid" 2>/dev/null; then
        return 0
    fi
    rm -f "$PID_FILE"
    return 1
}

stop_daemon() {
    local pid
    if [[ -f "$PID_FILE" ]]; then
        pid=$(cat "$PID_FILE" 2>/dev/null || true)
        if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
            kill -TERM "$pid" 2>/dev/null || true
            for _ in 1 2 3 4 5 6 7 8 9 10; do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.05
            done
            if kill -0 "$pid" 2>/dev/null; then
                kill -KILL "$pid" 2>/dev/null || true
            fi
        fi
        rm -f "$PID_FILE"
    fi
}

start_daemon() {
    local kelvin=$1
    stop_daemon
    if [[ ! -x "$BIN" ]]; then
        notify "Night light error" "Missing binary: $BIN"
        return 1
    fi
    "$BIN" "$kelvin" </dev/null >/dev/null 2>&1 &
    local pid=$!
    printf '%s' "$pid" > "$PID_FILE"
    sleep 0.1
    if ! kill -0 "$pid" 2>/dev/null; then
        rm -f "$PID_FILE"
        notify "Night light error" "Failed to start gamma control"
        return 1
    fi
    return 0
}

cmd_on() {
    local kelvin
    kelvin=$(get_kelvin)
    if start_daemon "$kelvin"; then
        state_set nightlight on
    else
        state_set nightlight off
        return 1
    fi
}

cmd_off() {
    stop_daemon
    state_set nightlight off
}

cmd_toggle() {
    if is_running; then
        cmd_off
    else
        cmd_on
    fi
}

cmd_status() {
    local kelvin
    kelvin=$(get_kelvin)
    if is_running; then
        printf 'on %s\n' "$kelvin"
    else
        printf 'off %s\n' "$kelvin"
    fi
}

cmd_set() {
    local raw=${1:-}
    if ! [[ "$raw" =~ ^[0-9]+$ ]]; then
        printf 'Usage: %s set <kelvin (%d-%d)>\n' "$0" "$MIN_KELVIN" "$MAX_KELVIN" >&2
        return 1
    fi
    local kelvin=$raw
    (( kelvin < MIN_KELVIN )) && kelvin=$MIN_KELVIN
    (( kelvin > MAX_KELVIN )) && kelvin=$MAX_KELVIN
    state_set kelvin "$kelvin"
    if is_running || [[ "$(state_get nightlight off)" == "on" ]]; then
        start_daemon "$kelvin" && state_set nightlight on
    fi
}

cmd_restore() {
    if [[ "$(state_get nightlight off)" == "on" ]]; then
        cmd_on
    else
        stop_daemon
    fi
}

case "${1:-status}" in
    on)      cmd_on ;;
    off)     cmd_off ;;
    toggle)  cmd_toggle ;;
    status)  cmd_status ;;
    set)     shift; cmd_set "${1:-}" ;;
    restore) cmd_restore ;;
    *)
        printf 'Usage: %s {on|off|toggle|status|set <kelvin>|restore}\n' "$0" >&2
        exit 1
        ;;
esac
