#!/usr/bin/env bash
# Quick settings menu: toggles stay open with the same row selected; submenus return to Settings on Esc.
# Supports MENU_CHOICE (run one action without fuzzel), MENU_SUBCHOICE (for warmth/brightness), MENU_DRY_RUN=1.
MENU_APP="Settings"
. "$(dirname "$0")/lib.sh"
. "${XDG_CONFIG_HOME:-$HOME/.config}/mango/scripts/lib.sh"

if [[ -z "${MENU_CHOICE:-}" ]] && menu_running; then
    pkill -x fuzzel
    exit 0
fi

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

run_cmd() {
    if [[ "${MENU_DRY_RUN:-0}" == "1" ]]; then
        printf '%s\n' "$*"
        return 0
    fi
    "$@" >/dev/null
}

gather_state() {
    (nmcli radio wifi > "$tmp_dir/wifi" 2>/dev/null || true) &
    ({ rfkill -n -o SOFT,HARD list bluetooth 2>/dev/null; echo "---"; bluetoothctl show 2>/dev/null; } > "$tmp_dir/bt" || true) &
    (makoctl mode > "$tmp_dir/mako" 2>/dev/null || true) &
    ("$SESSION_SCRIPTS/osd.sh" brightness status > "$tmp_dir/bright" 2>/dev/null || true) &
    (powerprofilesctl get > "$tmp_dir/power" 2>/dev/null || true) &
    (wpctl get-volume @DEFAULT_AUDIO_SINK@ > "$tmp_dir/vol" 2>/dev/null || true) &
    if [[ -x "$SESSION_SCRIPTS/nightlight.sh" ]]; then
        ("$SESSION_SCRIPTS/nightlight.sh" status > "$tmp_dir/nl" 2>/dev/null || true) &
    fi
    wait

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

    bright_pct=$(<"$tmp_dir/bright")
    bright_pct=${bright_pct:-unavailable}

    power_val=$(<"$tmp_dir/power")
    power_val=${power_val//$'\n'/}

    local vol_line vol_num
    vol_line=$(<"$tmp_dir/vol")
    if [[ "$vol_line" == *"[MUTED]"* ]]; then
        sound_val="muted"
        sound_glyph=$'\uf6a9'
    else
        vol_num=${vol_line#Volume: }
        vol_num=${vol_num%% *}
        if [[ "$vol_num" =~ ^([0-9]+)\.([0-9]{2}) ]]; then
            sound_val="$(( 10#${BASH_REMATCH[1]} * 100 + 10#${BASH_REMATCH[2]} ))%"
        else
            sound_val="on"
        fi
        sound_glyph=$'\uf028'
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
    add_row "brightness" $'\uf185' "Brightness"         "$bright_pct"
    if [[ -n "$power_val" ]]; then
        add_row "power"  $'\uf0e7' "Power profile"      "$power_val"
    fi
    add_row "sound"      "$sound_glyph" "Sound"         "$sound_val"
    add_row "network"    $'\uf0ac' "Network…"           ""
    add_row "bt-devices" $'\uf293' "Bluetooth devices…" ""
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
        pick=$(printf '%s\n' "${sub_lines[@]}" | menu "Warmth" --with-nth=1 --match-nth=1 --accept-nth=2 --only-match --lines="${#sub_lines[@]}" --select-index="$idx") || return 0
    fi
    run_cmd "$SESSION_SCRIPTS/nightlight.sh" set "$pick"
}

brightness_submenu() {
    local presets=(10 20 30 40 50 60 70 80 90 100)
    local pick
    if [[ -n "${MENU_SUBCHOICE:-}" ]]; then
        pick="${MENU_SUBCHOICE%\%}"
    else
        local cur=${bright_pct%\%}
        [[ $cur =~ ^[0-9]+$ ]] || cur=0
        local idx=$(( (cur + 5) / 10 - 1 ))
        (( idx < 0 )) && idx=0
        (( idx > 9 )) && idx=9
        local sub_lines=() p
        for p in "${presets[@]}"; do
            sub_lines+=("$(row $'\uf185' "${p}%")"$'\t'"$p")
        done
        pick=$(printf '%s\n' "${sub_lines[@]}" | menu "Brightness" --with-nth=1 --match-nth=1 --accept-nth=2 --only-match --lines="${#sub_lines[@]}" --select-index="$idx") || return 0
    fi
    run_cmd "$SESSION_SCRIPTS/osd.sh" brightness "${pick}%"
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
        warmth)
            warmth_submenu
            ;;
        awake)
            run_cmd "$SESSION_SCRIPTS/awake.sh" toggle
            ;;
        brightness)
            brightness_submenu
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
        sound)
            run_cmd "$SESSION_SCRIPTS/osd.sh" volume mute
            ;;
        network)
            if [[ "${MENU_DRY_RUN:-0}" == "1" ]]; then
                printf 'foot -e nmtui\n'
            else
                setsid -f foot -e nmtui >/dev/null 2>&1 </dev/null
            fi
            return 1
            ;;
        bt-devices)
            if [[ "${MENU_DRY_RUN:-0}" == "1" ]]; then
                printf 'foot -e bluetoothctl\n'
            else
                setsid -f foot -e bluetoothctl >/dev/null 2>&1 </dev/null
            fi
            return 1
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
        warmth)                      printf 'warmth' ;;
        awake|"keep awake")          printf 'awake' ;;
        brightness)                  printf 'brightness' ;;
        power|"power profile")       printf 'power' ;;
        sound|mute)                  printf 'sound' ;;
        network|"network…")          printf 'network' ;;
        bt-devices|"bluetooth devices"|"bluetooth devices…") printf 'bt-devices' ;;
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

selected_idx=0
while true; do
    gather_state
    build_rows
    choice=$(printf '%s\n' "${lines[@]}" | menu "Settings" --with-nth=1 --match-nth=1 --accept-nth=2 --only-match --lines="${#lines[@]}" --select-index="$selected_idx") || exit 0
    for i in "${!keys[@]}"; do
        if [[ "${keys[$i]}" == "$choice" ]]; then
            selected_idx=$i
            break
        fi
    done
    handle_choice "$choice" || break
done
