#!/usr/bin/env bash
# Quick settings menu: toggles stay open with the same row selected; Left returns from a submenu to Settings.
# Supports MENU_CHOICE (run one action without fuzzel), MENU_SUBCHOICE (for warmth or agent usage), MENU_DRY_RUN=1.
MENU_APP="Settings"
. "$(dirname "$0")/lib.sh"
. "${XDG_CONFIG_HOME:-$HOME/.config}/mango/scripts/lib.sh"
SCRIPT_DIR=$(dirname "$(realpath "$0")")
USAGE_HELPER="$SCRIPT_DIR/agent-usage.sh"

# Keep arrow navigation local to Settings. Ctrl+B/F still move the search cursor.
back_keys=(--override=key-bindings.cursor-left=Control+b
           --override=key-bindings.custom-1=Left)
select_keys=(--override=key-bindings.cursor-right=Control+f
             "--override=key-bindings.execute=Return KP_Enter Control+y Right")

if [[ -z "${MENU_CHOICE:-}" ]] && menu_running; then
    pkill -x fuzzel
    exit 0
fi

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

# Left is Fuzzel's custom-1 action (status 10). All other dismissals close Settings.
submenu_dismissed() {
    if (( $1 != 10 )); then
        exit 0
    fi
}

run_cmd() {
    if [[ "${MENU_DRY_RUN:-0}" == "1" ]]; then
        printf '%s\n' "$*"
        return 0
    fi
    "$@" >/dev/null
}

gather_state() {
    local -a pids=()
    (nmcli radio wifi > "$tmp_dir/wifi" 2>/dev/null || true) &
    pids+=($!)
    ({ rfkill -n -o SOFT,HARD list bluetooth 2>/dev/null; echo "---"; bluetoothctl show 2>/dev/null; } > "$tmp_dir/bt" || true) &
    pids+=($!)
    (makoctl mode > "$tmp_dir/mako" 2>/dev/null || true) &
    pids+=($!)
    (powerprofilesctl get > "$tmp_dir/power" 2>/dev/null || true) &
    pids+=($!)
    if [[ -x "$SESSION_SCRIPTS/nightlight.sh" ]]; then
        ("$SESSION_SCRIPTS/nightlight.sh" status > "$tmp_dir/nl" 2>/dev/null || true) &
        pids+=($!)
    fi
    wait "${pids[@]}"

    local raw
    raw=$(<"$tmp_dir/wifi")
    raw=${raw//$'\n'/}
    [[ "$raw" == "enabled" ]] && wifi_val="on" || wifi_val="off"

    bt_has_ctrl=0
    bt_blocked=0
    bt_powered=0
    local in_btctl=0 line
    while IFS= read -r line; do
        if [[ "$line" == "---" ]]; then
            in_btctl=1
            continue
        fi
        if (( ! in_btctl )); then
            [[ " $line " == *" blocked "* ]] && bt_blocked=1
        else
            if [[ "$line" == *"Powered:"* ]]; then
                bt_has_ctrl=1
                [[ "$line" == *"Powered: yes"* ]] && bt_powered=1
            fi
        fi
    done < "$tmp_dir/bt"
    if (( bt_has_ctrl && bt_powered && ! bt_blocked )); then
        bt_val="on"
    else
        bt_val="off"
    fi

    local mako_modes
    mako_modes=$(<"$tmp_dir/mako")
    if [[ $'\n'"$mako_modes"$'\n' == *$'\ndo-not-disturb\n'* ]]; then
        dnd_val="on"
    else
        dnd_val="off"
    fi

    if [[ -x "$SESSION_SCRIPTS/nightlight.sh" ]]; then
        nl_avail=1
        nl_state="off"
        nl_kelvin="4000"
        if [[ -s "$tmp_dir/nl" ]]; then
            read -r nl_state nl_kelvin < "$tmp_dir/nl"
            nl_state=${nl_state:-off}
            nl_kelvin=${nl_kelvin:-4000}
        fi
    else
        nl_avail=0
        nl_state="unavailable"
        nl_kelvin=""
    fi

    awake_val=$(state_get awake off)

    power_val=$(<"$tmp_dir/power")
    power_val=${power_val//$'\n'/}

    wallpaper_val="Solid Carbon"
    local theme_env="${XDG_CACHE_HOME:-$HOME/.cache}/dotmango/theme/theme.env"
    if [[ -r $theme_env ]]; then
        local WALLPAPER="" WALLPAPER_NAME="" ACCENT="" ACCENT_LIFT="" ACCENT_TERM="" ACCENT_LIGHT=""
        # shellcheck disable=SC1090
        . "$theme_env"
        [[ -n ${WALLPAPER_NAME:-} ]] && wallpaper_val=$WALLPAPER_NAME
    fi
}

build_rows() {
    keys=()
    lines=()
    add_row() {
        keys+=("$1")
        lines+=("$(row "$2" "$3" "${4:-}")"$'\t'"$1")
    }

    add_row "wifi"       $'\uf1eb' "Wi-Fi"              "$wifi_val"
    add_row "bluetooth"  $'\uf293' "Bluetooth"          "$bt_val"
    add_row "dnd"        $'\uf1f6' "Do Not Disturb"     "$dnd_val"
    add_row "nightlight" $'\uf186' "Night light"        "$nl_state"
    if (( nl_avail )); then
        add_row "warmth" $'\uf185' "Warmth"             "${nl_kelvin} K"
    else
        add_row "warmth" $'\uf185' "Warmth"             "unavailable"
    fi
    add_row "awake"      $'\uf0f4' "Keep awake"         "$awake_val"
    if [[ -n "$power_val" ]]; then
        add_row "power"  $'\uf0e7' "Power profile"      "$power_val"
    fi
    add_row "wallpaper"  $'\uf03e' "Wallpaper"          "$wallpaper_val"
    add_row "usage"      $'\uf080' "AI agent usage"
}

format_age() {
    local secs=$1
    if (( secs < 60 )); then
        printf 'just now'
    elif (( secs < 3600 )); then
        printf '%dm ago' $(( secs / 60 ))
    elif (( secs < 86400 )); then
        printf '%dh ago' $(( secs / 3600 ))
    else
        printf '%dd ago' $(( secs / 86400 ))
    fi
}

agent_usage_submenu() {
    case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *) PATH="$PATH:$HOME/.local/bin" ;;
    esac
    local helper="$SCRIPT_DIR/codex-usage.py"
    local subchoice=${MENU_SUBCHOICE:-}

    if [[ ${MENU_DRY_RUN:-0} == 1 ]]; then
        case "${subchoice,,}" in
            agy)   printf 'agy usage\n'; return ;;
            codex) printf 'python3 %s\n' "$helper"; return ;;
            "")
                printf 'agy\n  agy usage\nCodex\n  python3 %s\n' "$helper"
                return
                ;;
            *) return 2 ;;
        esac
    fi

    # Keep single-agent output available for scripted callers.
    case "${subchoice,,}" in
        agy)   "$USAGE_HELPER" read-sync agy; return ;;
        codex) "$USAGE_HELPER" read-sync codex; return ;;
        "") ;;
        *) return 2 ;;
    esac

    local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/dotmango/agent-usage"
    local ttl=${AGENT_USAGE_TTL:-300} err_backoff=${AGENT_USAGE_ERR_BACKOFF:-60}
    local force=0

    while true; do
        local now=$EPOCHSECONDS
        local installed_count=0 has_any_cache=0 oldest_updated=0 any_recent_err=0 needs_refresh=0
        local -a agents=(agy codex) labels=(agy Codex)
        local idx agent label cache err_file updated err_ts is_installed in_err_backoff body

        : > "$tmp_dir/usage-input"
        for idx in "${!agents[@]}"; do
            agent=${agents[$idx]}
            label=${labels[$idx]}
            cache="$cache_dir/$agent"
            err_file="$cache.err"
            is_installed=0
            command -v "$agent" >/dev/null && is_installed=1

            if (( ! is_installed )); then
                body="$agent is not installed"
            else
                (( installed_count++ ))
                updated=$(stat -c %Y "$cache" 2>/dev/null) || updated=0
                err_ts=$(stat -c %Y "$err_file" 2>/dev/null) || err_ts=0
                in_err_backoff=0
                if (( err_ts >= updated && now >= err_ts && now - err_ts < err_backoff )); then
                    in_err_backoff=1
                    any_recent_err=1
                fi

                if [[ -s $cache ]]; then
                    has_any_cache=1
                    if (( oldest_updated == 0 || updated < oldest_updated )); then
                        oldest_updated=$updated
                    fi
                    if (( force || ( (now < updated || now - updated >= ttl) && ! in_err_backoff ) )); then
                        needs_refresh=1
                    fi
                    body=$(<"$cache")
                elif (( force || ! in_err_backoff )); then
                    needs_refresh=1
                    body="Refreshing…"
                else
                    body="Usage unavailable. Check sign-in and connection."
                fi
            fi

            printf '%s\n  %s\n' "$label" "${body//$'\n'/$'\n  '}" >> "$tmp_dir/usage-input"
        done

        local -a mesg_args=()
        local age_str=""
        if (( has_any_cache )); then
            local age=$(( now - oldest_updated ))
            (( age < 0 )) && age=0
            age_str=$(format_age "$age")
        fi
        if (( installed_count > 0 )); then
            if (( needs_refresh )); then
                if (( has_any_cache )); then
                    mesg_args=(--mesg="Updated $age_str · refreshing…")
                else
                    mesg_args=(--mesg="Refreshing…")
                fi
            elif (( any_recent_err )); then
                if (( has_any_cache )); then
                    mesg_args=(--mesg="Updated $age_str · refresh failed · Ctrl+R to retry")
                else
                    mesg_args=(--mesg="Refresh failed · Ctrl+R to retry")
                fi
            else
                mesg_args=(--mesg="Updated $age_str · Ctrl+R to refresh")
            fi
        fi

        local reload_flag="$tmp_dir/usage-reload"
        rm -f "$reload_flag"
        fuzzel --dmenu --config "$MENU_DIR/fuzzel.ini" --prompt "AI agent usage  " \
            "${back_keys[@]}" --override=key-bindings.custom-2=Control+r "${mesg_args[@]}" \
            --placeholder="Account quota" --only-match --width=80 --lines=10 \
            < "$tmp_dir/usage-input" >/dev/null &
        local fuzzel_pid=$!

        local watcher_pid=""
        if (( needs_refresh )); then
            local -a refresh_args=()
            (( force )) && refresh_args+=(--force)
            (
                "$USAGE_HELPER" refresh "${refresh_args[@]}" </dev/null >/dev/null 2>&1 &
                wait "$!"
                if kill -0 "$fuzzel_pid" 2>/dev/null; then
                    : > "$reload_flag"
                    kill -TERM "$fuzzel_pid" 2>/dev/null || true
                fi
            ) </dev/null >/dev/null 2>&1 &
            watcher_pid=$!
        fi

        local status=0
        wait "$fuzzel_pid" || status=$?
        if [[ -n $watcher_pid ]]; then
            kill "$watcher_pid" 2>/dev/null || true
            wait "$watcher_pid" 2>/dev/null || true
        fi

        if [[ -f $reload_flag ]] && (( status == 143 )); then
            force=0
            continue
        elif (( status == 11 )); then
            force=1
            continue
        elif (( status == 0 )); then
            return 0
        else
            submenu_dismissed "$status"
            return 0
        fi
    done
}

wallpaper_submenu() {
    if [[ ! -x "$SESSION_SCRIPTS/theme.sh" ]]; then
        notify "Wallpaper" "Wallpaper helper is unavailable"
        return 0
    fi
    if [[ -n "${MENU_SUBCHOICE:-}" ]]; then
        case "${MENU_SUBCHOICE,,}" in
            next|prev) run_cmd "$SESSION_SCRIPTS/theme.sh" "${MENU_SUBCHOICE,,}" ;;
            *)         run_cmd "$SESSION_SCRIPTS/theme.sh" set "$MENU_SUBCHOICE" ;;
        esac
        return 0
    fi
    while true; do
        local -a sub_lines=()
        local idx=0 i=0 target label mark pick
        while IFS=$'\t' read -r target label mark; do
            [[ -n $target ]] || continue
            [[ $mark == "current" ]] && idx=$i
            sub_lines+=("$(row $'\uf03e' "$label" "$mark")"$'\t'"$target")
            ((i++))
        done < <("$SESSION_SCRIPTS/theme.sh" list)
        (( ${#sub_lines[@]} > 0 )) || return 0
        pick=$(printf '%s\n' "${sub_lines[@]}" | menu "Wallpaper" "${back_keys[@]}" "${select_keys[@]}" --with-nth=1 --match-nth=1 --accept-nth=2 --only-match --lines="${#sub_lines[@]}" --select-index="$idx") || { submenu_dismissed "$?"; return 0; }
        run_cmd "$SESSION_SCRIPTS/theme.sh" set "$pick"
    done
}

warmth_submenu() {
    if (( ! nl_avail )); then
        notify "Night light" "Night light is unavailable"
        return 0
    fi
    local presets=(2500 3000 3500 4000 4500 5000 5500 6000 6500)
    local pick
    if [[ -n "${MENU_SUBCHOICE:-}" ]]; then
        pick="$MENU_SUBCHOICE"
    else
        local sub_lines=() idx=0 i=0 k mark
        for k in "${presets[@]}"; do
            mark=""
            [[ "$k" == "$nl_kelvin" ]] && { idx=$i; mark="current"; }
            sub_lines+=("$(row $'\uf185' "${k} K" "$mark")"$'\t'"$k")
            ((i++))
        done
        pick=$(printf '%s\n' "${sub_lines[@]}" | menu "Warmth" "${back_keys[@]}" "${select_keys[@]}" --with-nth=1 --match-nth=1 --accept-nth=2 --only-match --lines="${#sub_lines[@]}" --select-index="$idx") || { submenu_dismissed "$?"; return 0; }
    fi
    run_cmd "$SESSION_SCRIPTS/nightlight.sh" set "$pick"
}

handle_choice() {
    case "$1" in
        wifi)
            if [[ "$wifi_val" == "on" ]]; then
                run_cmd nmcli radio wifi off
            else
                run_cmd nmcli radio wifi on
            fi
            ;;
        bluetooth)
            if [[ "$bt_val" == "on" ]]; then
                run_cmd bluetoothctl power off
            else
                if (( bt_blocked )); then
                    run_cmd rfkill unblock bluetooth
                fi
                if (( bt_has_ctrl )) || [[ "${MENU_DRY_RUN:-0}" == "1" ]]; then
                    run_cmd bluetoothctl power on
                else
                    notify "Bluetooth" "No controller available"
                fi
            fi
            ;;
        dnd)
            run_cmd makoctl mode -t do-not-disturb
            bar_refresh 8
            ;;
        nightlight)
            if (( nl_avail )); then
                run_cmd "$SESSION_SCRIPTS/nightlight.sh" toggle
            else
                notify "Night light" "Night light is unavailable"
            fi
            ;;
        usage)
            agent_usage_submenu || return $?
            ;;
        wallpaper)
            wallpaper_submenu
            ;;
        warmth)
            warmth_submenu
            ;;
        awake)
            run_cmd "$SESSION_SCRIPTS/awake.sh" toggle
            ;;
        power)
            local next
            case "$power_val" in
                power-saver) next="balanced" ;;
                balanced)    next="performance" ;;
                *)           next="power-saver" ;;
            esac
            run_cmd powerprofilesctl set "$next"
            ;;
        *)
            printf 'Unknown choice: %s\n' "$1" >&2
            return 2
            ;;
    esac
    return 0
}

resolve_menu_choice() {
    case "${1,,}" in
        wifi|wi-fi)                  printf 'wifi' ;;
        bluetooth|bt)                printf 'bluetooth' ;;
        dnd|"do not disturb")        printf 'dnd' ;;
        nightlight|"night light")    printf 'nightlight' ;;
        usage|"ai agent usage")      printf 'usage' ;;
        wallpaper)                   printf 'wallpaper' ;;
        warmth)                      printf 'warmth' ;;
        awake|"keep awake")          printf 'awake' ;;
        power|"power profile")       printf 'power' ;;
        *)                           printf '%s' "$1" ;;
    esac
}

if [[ -n "${MENU_CHOICE:-}" ]]; then
    gather_state
    build_rows
    choice=$(resolve_menu_choice "$MENU_CHOICE")
    handle_choice "$choice" || exit $?
    exit 0
fi

if [[ -x "$USAGE_HELPER" && "${MENU_DRY_RUN:-0}" != "1" ]]; then
    ( "$USAGE_HELPER" warm </dev/null >/dev/null 2>&1 & )
fi

selected_idx=0
while true; do
    gather_state
    build_rows
    choice=$(printf '%s\n' "${lines[@]}" | menu "Settings" "${back_keys[@]}" "${select_keys[@]}" --with-nth=1 --match-nth=1 --accept-nth=2 --only-match --lines="${#lines[@]}" --select-index="$selected_idx") || exit 0
    for i in "${!keys[@]}"; do
        if [[ "${keys[$i]}" == "$choice" ]]; then
            selected_idx=$i
            break
        fi
    done
    handle_choice "$choice" || break
done
