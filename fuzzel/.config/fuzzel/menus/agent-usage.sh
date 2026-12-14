#!/usr/bin/env bash
# Background cache, refresh, and daemon helper for AI agent usage in Settings.
set -u
umask 077

case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$PATH:$HOME/.local/bin" ;;
esac

SCRIPT_DIR=$(dirname "$(realpath "$0")")
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/dotmango/agent-usage"
TTL=${AGENT_USAGE_TTL:-300}
ERR_BACKOFF=${AGENT_USAGE_ERR_BACKOFF:-60}
FORCE_COALESCE=${AGENT_USAGE_FORCE_COALESCE:-5}
DAEMON_LOCK="${XDG_RUNTIME_DIR:-/tmp}/dotmango-agent-usage-daemon.lock"

format_agy() {
    local model window value reset local_reset
    while IFS=$'\t' read -r model window value reset; do
        if [[ -z $value ]]; then
            printf '%s\n' "$model"
            continue
        fi
        [[ $value == *% ]] && value+=" left"
        if [[ -n $reset ]]; then
            local_reset=$(date -d "$reset" '+%a, %b %-d at %-I:%M %p %Z' 2>/dev/null) || local_reset=$reset
            reset=" · resets $local_reset"
        fi
        printf '%s · %s · %s%s\n' "$model" "${window% Limit Remaining}" "$value" "$reset"
    done
}

refresh_agent() (
    local agent=$1 force=${2:-0} nonblock=${3:-0}
    local cache="$CACHE_DIR/$agent" err_file="$CACHE_DIR/$agent.err"
    local updated err_ts raw usage

    command -v "$agent" >/dev/null || return 0
    mkdir -p "$CACHE_DIR" || return 1
    exec 9>"$cache.lock" || return 1
    if (( nonblock )); then
        flock -n 9 || return 0
    else
        flock -x 9 || return 1
    fi

    updated=$(stat -c %Y "$cache" 2>/dev/null) || updated=0
    err_ts=$(stat -c %Y "$err_file" 2>/dev/null) || err_ts=0

    if (( force == 0 )); then
        if [[ -s $cache ]] && (( EPOCHSECONDS >= updated && EPOCHSECONDS - updated < TTL )); then
            return 0
        fi
        if (( err_ts >= updated && EPOCHSECONDS >= err_ts && EPOCHSECONDS - err_ts < ERR_BACKOFF )); then
            return 0
        fi
    else
        if [[ -s $cache ]] && (( EPOCHSECONDS >= updated && EPOCHSECONDS - updated < FORCE_COALESCE )); then
            return 0
        fi
    fi

    case "$agent" in
        agy)
            if raw=$(NO_COLOR=1 timeout -k 1 15 agy usage 2>/dev/null 8>&- 9>&-) && [[ -n $raw ]]; then
                usage=$(format_agy <<< "$raw")
            else
                usage=""
            fi
            ;;
        codex)
            usage=$(NO_COLOR=1 timeout -k 1 15 python3 "$SCRIPT_DIR/codex-usage.py" 2>/dev/null 8>&- 9>&-) || usage=""
            ;;
        *)
            return 2
            ;;
    esac

    if [[ -n $usage ]]; then
        if printf '%s\n' "$usage" > "$cache.new.$BASHPID" && mv -f "$cache.new.$BASHPID" "$cache"; then
            rm -f "$err_file"
            return 0
        fi
        rm -f "$cache.new.$BASHPID"
        return 1
    fi

    rm -f "$cache.new.$BASHPID"
    : > "$err_file"
    return 1
)

refresh_all() {
    local force=${1:-0} nonblock=${2:-0}
    shift 2 || true
    local -a agents=("$@") pids=()
    (( ${#agents[@]} == 0 )) && agents=(agy codex)

    local agent rc=0 pid
    for agent in "${agents[@]}"; do
        refresh_agent "$agent" "$force" "$nonblock" &
        pids+=($!)
    done
    for pid in "${pids[@]}"; do
        wait "$pid" || rc=1
    done
    return "$rc"
}

read_sync() {
    local agent=$1 cache="$CACHE_DIR/$1" updated
    if ! command -v "$agent" >/dev/null; then
        printf '%s is not installed\n' "$agent"
        return 0
    fi
    updated=$(stat -c %Y "$cache" 2>/dev/null) || updated=0
    if [[ -s $cache ]] && (( EPOCHSECONDS >= updated && EPOCHSECONDS - updated < TTL )); then
        cat "$cache"
        return 0
    fi
    if refresh_agent "$agent" 0 0 && [[ -s $cache ]]; then
        cat "$cache"
    elif [[ -s $cache ]]; then
        printf 'Refresh failed · last updated %s\n' "$(date -r "$cache" '+%b %-d, %-I:%M %p %Z')"
        cat "$cache"
    else
        printf 'Usage unavailable. Check sign-in and connection.\n'
    fi
}

session_alive() {
    [[ -n ${WAYLAND_DISPLAY:-} && -S "${XDG_RUNTIME_DIR:-/run/user/$UID}/$WAYLAND_DISPLAY" ]]
}

run_daemon_locked() {
    local sleep_pid=""
    renice -n 15 "$$" >/dev/null 2>&1 || true
    trap '[[ -n $sleep_pid ]] && kill "$sleep_pid" 2>/dev/null || true; exit 0' TERM INT
    while session_alive; do
        if ! pgrep -u "$UID" -x swaylock >/dev/null 2>&1; then
            refresh_all 0 1 8>&- || true
        fi
        sleep 60 8>&- &
        sleep_pid=$!
        wait "$sleep_pid" || break
        sleep_pid=""
    done
}

case "${1:-}" in
    refresh)
        shift
        force=0
        nonblock=0
        while (( $# > 0 )); do
            case "$1" in
                --force) force=1 ;;
                --nonblock) nonblock=1 ;;
                --) shift; break ;;
                -*) printf 'Unknown option: %s\n' "$1" >&2; exit 2 ;;
                *) break ;;
            esac
            shift
        done
        refresh_all "$force" "$nonblock" "$@"
        ;;
    read-sync)
        [[ -n ${2:-} ]] || { printf 'Usage: %s read-sync <agy|codex>\n' "$0" >&2; exit 2; }
        read_sync "$2"
        ;;
    daemon)
        exec 8>"$DAEMON_LOCK" && flock -n 8 || exit 0
        session_alive || exit 0
        run_daemon_locked
        ;;
    warm)
        if session_alive && exec 8>"$DAEMON_LOCK" 2>/dev/null && flock -n 8; then
            run_daemon_locked
        else
            refresh_all 0 1 || true
        fi
        ;;
    *)
        printf 'Usage: %s {refresh [--force] [--nonblock] [agents...]|read-sync <agent>|daemon|warm}\n' "$0" >&2
        exit 2
        ;;
esac
